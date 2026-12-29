// Copyright 2025 Google LLC
//
// Licensed under the Apache License, Version 2.0 (the "License");
// you may not use this file except in compliance with the License.
// You may obtain a copy of the License at
//
//      http://www.apache.org/licenses/LICENSE-2.0
//
// Unless required by applicable law or agreed to in writing, software
// distributed under the License is distributed on an "AS IS" BASIS,
// WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
// See the License for the specific language governing permissions and
// limitations under the License.

// Package auth provides Gin authentication middleware for IAP and Google OIDC tokens.
package auth

import (
	"context"
	"encoding/base64"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"log"
	"net/http"
	"os"
	"strings"

	"github.com/gin-gonic/gin"
	"google.golang.org/api/idtoken"
	"google.golang.org/api/option"
)

const (
	// IAPAssertionHeader is the HTTP header injected by Identity-Aware Proxy containing a signed JWT.
	IAPAssertionHeader = "X-Goog-IAP-JWT-Assertion"

	iapIssuer         = "https://cloud.google.com/iap"
	googleIssuerHTTPS = "https://accounts.google.com"
	googleIssuerPlain = "accounts.google.com"
	maxAudienceBytes  = 4096

	// Signing algorithms. IAP signs its assertions with ES256 and Google signs
	// OIDC ID tokens with RS256.
	iapSigningAlgorithm  = "ES256"
	oidcSigningAlgorithm = "RS256"

	// es256SignatureBytes is the size of an ES256 JWS signature: the 32-byte R
	// and S values, concatenated.
	es256SignatureBytes = 64
)

// Options configures JWT verification for NewMiddleware.
type Options struct {
	GoogleClientID  string
	IAPAudience     string
	IAPAudienceFile string
	AllowedDomain   string
	// AllowedEmails lists the email addresses that are authorized in addition
	// to the accounts of AllowedDomain. Matching ignores case.
	AllowedEmails []string
	HTTPClient    *http.Client
	Logger        *log.Logger
}

// NewMiddleware creates a Gin middleware that enforces cryptographic JWT verification
// via Identity-Aware Proxy signed headers (ES256) and/or Google OIDC Bearer ID tokens (RS256).
// If neither audience is configured at request time, all requests fail closed with HTTP 401.
func NewMiddleware(ctx context.Context, opts Options) (gin.HandlerFunc, error) {
	var validatorOpts []option.ClientOption
	if opts.HTTPClient != nil {
		validatorOpts = append(validatorOpts, option.WithHTTPClient(opts.HTTPClient))
	}

	validator, err := idtoken.NewValidator(ctx, validatorOpts...)
	if err != nil {
		return nil, fmt.Errorf("creating ID token validator: %v", err)
	}

	logger := opts.Logger
	if logger == nil {
		logger = log.Default()
	}

	googleClientID := strings.TrimSpace(opts.GoogleClientID)
	staticIAPAudience := strings.TrimSpace(opts.IAPAudience)
	iapAudienceFile := strings.TrimSpace(opts.IAPAudienceFile)
	allowedDomain := strings.TrimSpace(opts.AllowedDomain)
	allowedEmails := make(map[string]bool)
	for _, allowedEmail := range opts.AllowedEmails {
		if normalized := strings.ToLower(strings.TrimSpace(allowedEmail)); normalized != "" {
			allowedEmails[normalized] = true
		}
	}

	return func(c *gin.Context) {
		iapAudience := staticIAPAudience
		if iapAudience == "" && iapAudienceFile != "" {
			loaded, readErr := readAudienceFile(iapAudienceFile)
			if readErr != nil && !errors.Is(readErr, os.ErrNotExist) {
				logger.Printf("Failed reading IAP audience file %q: %v", iapAudienceFile, readErr)
			}
			iapAudience = loaded
		}

		if iapAudience == "" && googleClientID == "" {
			logger.Printf("Authentication rejected: neither IAP audience nor GOOGLE_CLIENT_ID is configured")
			c.AbortWithStatusJSON(http.StatusUnauthorized, gin.H{"error": "Service authentication is not configured"})
			return
		}

		var payload *idtoken.Payload
		viaIAP := false

		iapToken := strings.TrimSpace(c.GetHeader(IAPAssertionHeader))
		switch {
		case iapToken != "" && iapAudience != "":
			validated, valErr := validateIAPToken(c.Request.Context(), validator, iapToken, iapAudience)
			if valErr != nil {
				logger.Printf("IAP token validation failed: %v", valErr)
				c.AbortWithStatusJSON(http.StatusUnauthorized, gin.H{"error": "Invalid IAP authentication assertion"})
				return
			}
			payload = validated
			viaIAP = true

		case googleClientID != "":
			bearerToken, hdrErr := extractBearerToken(c.GetHeader("Authorization"))
			if hdrErr != nil {
				c.AbortWithStatusJSON(http.StatusUnauthorized, gin.H{"error": hdrErr.Error()})
				return
			}
			validated, valErr := validateOIDCToken(c.Request.Context(), validator, bearerToken, googleClientID)
			if valErr != nil {
				logger.Printf("Bearer token validation failed: %v", valErr)
				c.AbortWithStatusJSON(http.StatusUnauthorized, gin.H{"error": "Invalid or expired Bearer token"})
				return
			}
			payload = validated

		default:
			c.AbortWithStatusJSON(http.StatusUnauthorized, gin.H{"error": "IAP authentication assertion required"})
			return
		}

		hostedDomain, _ := payload.Claims["hd"].(string)
		email, _ := payload.Claims["email"].(string)
		verifiedEmail, _ := payload.Claims["email_verified"].(bool)

		// When a domain or an email allow-list is configured, the caller must
		// match at least one of them. IAP assertions carry no email_verified
		// claim: IAP asserts the email itself. Bearer ID tokens must have a
		// verified email to match the allow-list.
		if allowedDomain != "" || len(allowedEmails) > 0 {
			domainAllowed := allowedDomain != "" && strings.EqualFold(hostedDomain, allowedDomain)
			emailAllowed := email != "" && allowedEmails[strings.ToLower(email)] && (viaIAP || verifiedEmail)
			if !domainAllowed && !emailAllowed {
				logger.Printf("Access denied for subject %q: hosted domain %q does not match %q and the email is not in the allow-list", payload.Subject, hostedDomain, allowedDomain)
				message := "Access restricted to allow-listed accounts"
				if allowedDomain != "" {
					message = fmt.Sprintf("Access restricted to domain %q", allowedDomain)
				}
				c.AbortWithStatusJSON(http.StatusForbidden, gin.H{"error": message})
				return
			}
		}

		c.Set("userID", payload.Subject)
		c.Set("userEmail", email)
		c.Set("verifiedEmail", verifiedEmail)
		c.Set("userHostedDomain", hostedDomain)

		c.Next()
	}, nil
}

func validateIAPToken(ctx context.Context, validator *idtoken.Validator, token, audience string) (*idtoken.Payload, error) {
	if err := requireAlgorithm(token, iapSigningAlgorithm); err != nil {
		return nil, fmt.Errorf("verifying IAP JWT: %v", err)
	}
	if err := requireES256SignatureLength(token); err != nil {
		return nil, fmt.Errorf("verifying IAP JWT: %v", err)
	}
	payload, err := validator.Validate(ctx, token, audience)
	if err != nil {
		return nil, fmt.Errorf("verifying IAP JWT: %v", err)
	}
	if payload.Issuer != iapIssuer {
		return nil, fmt.Errorf("unexpected IAP issuer %q", payload.Issuer)
	}
	return payload, nil
}

func validateOIDCToken(ctx context.Context, validator *idtoken.Validator, token, audience string) (*idtoken.Payload, error) {
	if err := requireAlgorithm(token, oidcSigningAlgorithm); err != nil {
		return nil, fmt.Errorf("verifying OIDC JWT: %v", err)
	}
	payload, err := validator.Validate(ctx, token, audience)
	if err != nil {
		return nil, fmt.Errorf("verifying OIDC JWT: %v", err)
	}
	if payload.Issuer != googleIssuerHTTPS && payload.Issuer != googleIssuerPlain {
		return nil, fmt.Errorf("unexpected OIDC issuer %q", payload.Issuer)
	}
	return payload, nil
}

// requireAlgorithm checks that the header of the compact JWT token declares the
// signing algorithm want. The validator selects the key set from the declared
// algorithm, so this pins each authentication path to one key set. It does not
// verify the signature.
func requireAlgorithm(token, want string) error {
	headerSegment, _, ok := strings.Cut(token, ".")
	if !ok {
		return errors.New("malformed JWT")
	}
	headerJSON, err := base64.RawURLEncoding.DecodeString(headerSegment)
	if err != nil {
		return errors.New("malformed JWT header encoding")
	}
	var header struct {
		Algorithm string `json:"alg"`
	}
	if err := json.Unmarshal(headerJSON, &header); err != nil {
		return errors.New("malformed JWT header")
	}
	if header.Algorithm != want {
		return fmt.Errorf("unexpected signing algorithm %q, want %q", header.Algorithm, want)
	}
	return nil
}

// requireES256SignatureLength checks that the signature segment of the compact
// JWT token decodes to exactly the size of an ES256 signature. Versions of
// google.golang.org/api/idtoken before v0.316.0 panic on a shorter signature.
// This check keeps a malformed assertion a 401 whatever the library version.
// It does not verify the signature.
func requireES256SignatureLength(token string) error {
	segments := strings.Split(token, ".")
	if len(segments) != 3 {
		return errors.New("malformed JWT")
	}
	signature, err := base64.RawURLEncoding.DecodeString(segments[2])
	if err != nil {
		return errors.New("malformed JWT signature encoding")
	}
	if len(signature) != es256SignatureBytes {
		return fmt.Errorf("unexpected ES256 signature length %d, want %d", len(signature), es256SignatureBytes)
	}
	return nil
}

func extractBearerToken(authHeader string) (string, error) {
	trimmed := strings.TrimSpace(authHeader)
	if trimmed == "" {
		return "", errors.New("Authorization header required")
	}
	scheme, token, ok := strings.Cut(trimmed, " ")
	token = strings.TrimSpace(token)
	if !ok || !strings.EqualFold(scheme, "bearer") || token == "" || strings.ContainsAny(token, " \t\r\n") {
		return "", errors.New("Authorization header format must be 'Bearer {token}'")
	}
	return token, nil
}

func readAudienceFile(path string) (string, error) {
	f, err := os.Open(path)
	if err != nil {
		return "", err
	}
	defer f.Close()

	data, err := io.ReadAll(io.LimitReader(f, maxAudienceBytes))
	if err != nil {
		return "", err
	}
	return strings.TrimSpace(string(data)), nil
}
