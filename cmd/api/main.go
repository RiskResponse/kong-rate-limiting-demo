// Package main is the entry point for the API application
package main

import (
	"context"
	"fmt"
	"os"

	"kong-hybrid-rate-limit-tiers-demo/internal/config"
	"kong-hybrid-rate-limit-tiers-demo/internal/logger"
	"kong-hybrid-rate-limit-tiers-demo/internal/server"
)

func main() {
	// Load configuration
	cfg, err := config.Load()
	if err != nil {
		fmt.Fprintf(os.Stderr, "Failed to load configuration: %v\n", err)
		os.Exit(1)
	}

	// Create logger
	log := logger.NewDefault()
	logger.SetGlobalLogger(log)

	log.Info().Msg("Starting API application")

	// Create and start server
	srv, err := server.New(cfg, log)
	if err != nil {
		log.Fatal().Err(err).Msg("Failed to create server")
	}

	// Start server with context
	ctx := context.Background()
	if err := srv.Start(ctx); err != nil {
		log.Fatal().Err(err).Msg("Server failed")
	}
}
