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

// The server command runs the ComfyUI workflow-api HTTP server.
package main

import (
	"comfyui-api-service/comfyui"
	"comfyui-api-service/internal/api"
	"comfyui-api-service/internal/config"
	_ "comfyui-api-service/internal/docs"
	"context"
	"fmt"
	"log"
)

// @title           ComfyUI API Service via Gin
// @version         1.0
// @description     Exposes ComfyUI client functions as a RESTful API secured by IAP or Google OIDC ID tokens.
// @termsOfService  http://swagger.io/terms/

// @contact.name   API Support
// @contact.url    http://www.swagger.io/support
// @contact.email  support@swagger.io

// @license.name  Apache 2.0
// @license.url   http://www.apache.org/licenses/LICENSE-2.0.html

// @host            localhost:8080
// @BasePath        /api/v1

// @securityDefinitions.apikey BearerAuth
// @in header
// @name Authorization
// @description Type "Bearer" followed by a space and a valid Google OIDC ID token.

// @externalDocs.description  OpenAPI
// @externalDocs.url          https://swagger.io/resources/open-api/
func main() {
	cfg, err := config.Load()
	if err != nil {
		log.Fatalf("Failed to load configuration: %v", err)
	}

	if !cfg.HasAuthConfig() {
		log.Println("WARNING: Neither IAP_AUDIENCE, IAP_AUDIENCE_FILE, nor GOOGLE_CLIENT_ID is set; all /api/v1 requests will fail closed with HTTP 401")
	}

	if cfg.GoogleClientID != "" && cfg.AllowedAuthDomain == "" && len(cfg.AllowedAuthEmails) == 0 {
		log.Println("WARNING: GOOGLE_CLIENT_ID is set without ALLOWED_AUTH_DOMAIN or ALLOWED_AUTH_EMAILS; Bearer mode accepts any Google-signed ID token issued for this audience, including tokens for service accounts")
	}

	comfyClient, err := comfyui.NewClient(cfg.ComfyUIBaseURL)
	if err != nil {
		log.Fatalf("Failed to create ComfyUI client: %v", err)
	}

	router, err := api.SetupRouter(context.Background(), cfg, comfyClient)
	if err != nil {
		log.Fatalf("Failed to set up HTTP router: %v", err)
	}

	serverAddr := fmt.Sprintf(":%s", cfg.ServerPort)
	log.Printf("Starting server on %s in %s mode", serverAddr, cfg.GinMode)
	log.Printf("ComfyUI Backend URL: %s", cfg.ComfyUIBaseURL)
	if cfg.GoogleClientID != "" {
		log.Printf("Configured OIDC Audience (GOOGLE_CLIENT_ID): %q", cfg.GoogleClientID)
	}
	if cfg.IAPAudience != "" {
		log.Printf("Configured IAP Audience: %q", cfg.IAPAudience)
	}
	if cfg.IAPAudienceFile != "" {
		log.Printf("Configured IAP Audience File: %q", cfg.IAPAudienceFile)
	}
	if cfg.AllowedAuthDomain != "" {
		log.Printf("Allowed Auth Domain: %q", cfg.AllowedAuthDomain)
	}
	if len(cfg.AllowedAuthEmails) > 0 {
		log.Printf("Allowed Auth Emails: %d configured", len(cfg.AllowedAuthEmails))
	}
	if cfg.EnableSwagger {
		log.Printf("Swagger UI available at http://localhost%s/swagger/index.html", serverAddr)
	}

	if err := router.Run(serverAddr); err != nil {
		log.Fatalf("Failed to run server: %v", err)
	}
}
