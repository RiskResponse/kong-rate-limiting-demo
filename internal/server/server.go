// Package server provides the HTTP server implementation
package server

import (
	"context"
	"fmt"
	"net/http"
	"os"
	"os/signal"
	"syscall"
	"time"

	"kong-hybrid-rate-limit-tiers-demo/internal/config"
	"kong-hybrid-rate-limit-tiers-demo/internal/handlers"
	"kong-hybrid-rate-limit-tiers-demo/internal/logger"
	"kong-hybrid-rate-limit-tiers-demo/internal/middleware"
)

// Server represents the HTTP server
type Server struct {
	config     *config.Config
	logger     *logger.Logger
	httpServer *http.Server
	handlers   *handlers.Service
}

// New creates a new server instance
func New(cfg *config.Config, log *logger.Logger) (*Server, error) {
	// Create handlers service
	handlersSvc := handlers.NewService(cfg, log)

	// Create HTTP server
	mux := setupRoutes(handlersSvc, log)

	server := &http.Server{
		Addr:         ":" + cfg.Server.Port,
		Handler:      mux,
		ReadTimeout:  cfg.Server.ReadTimeout,
		WriteTimeout: cfg.Server.WriteTimeout,
		IdleTimeout:  cfg.Server.IdleTimeout,
	}

	return &Server{
		config:     cfg,
		logger:     log,
		httpServer: server,
		handlers:   handlersSvc,
	}, nil
}

// Start starts the HTTP server
func (s *Server) Start(ctx context.Context) error {
	// Setup graceful shutdown
	ctx, cancel := context.WithCancel(ctx)
	defer cancel()

	// Channel to listen for interrupt signals
	sigChan := make(chan os.Signal, 1)
	signal.Notify(sigChan, os.Interrupt, syscall.SIGTERM)

	// Start server in goroutine
	errChan := make(chan error, 1)
	go func() {
		s.logger.Info().
			Str("address", s.httpServer.Addr).
			Msg("Starting HTTP server")

		if err := s.httpServer.ListenAndServe(); err != nil && err != http.ErrServerClosed {
			errChan <- fmt.Errorf("server failed to start: %w", err)
		}
	}()

	// Wait for shutdown signal or error
	select {
	case err := <-errChan:
		return err
	case sig := <-sigChan:
		s.logger.Info().
			Str("signal", sig.String()).
			Msg("Shutdown signal received")

		return s.shutdown(ctx)
	case <-ctx.Done():
		return s.shutdown(ctx)
	}
}

// shutdown gracefully shuts down the server
func (s *Server) shutdown(ctx context.Context) error {
	s.logger.Info().Msg("Starting graceful shutdown")

	// Create shutdown context with timeout
	shutdownCtx, cancel := context.WithTimeout(ctx, s.config.Server.ShutdownTimeout)
	defer cancel()

	// Shutdown HTTP server
	if err := s.httpServer.Shutdown(shutdownCtx); err != nil {
		s.logger.Error().Err(err).Msg("Error during HTTP server shutdown")
	}

	s.logger.Info().Msg("Graceful shutdown completed")
	return nil
}

// setupRoutes configures the HTTP routes and middleware
func setupRoutes(h *handlers.Service, log *logger.Logger) http.Handler {
	mux := http.NewServeMux()

	// Health endpoints
	mux.HandleFunc("/health", h.Health)
	mux.HandleFunc("/api/health", h.Health)

	// Tier/introspection endpoints (headers injected by Kong)
	mux.HandleFunc("/whoami", h.WhoAmI)
	mux.HandleFunc("/api/whoami", h.WhoAmI)
	mux.HandleFunc("/hello", h.Hello)
	mux.HandleFunc("/api/hello", h.Hello)

	// Root endpoint
	mux.HandleFunc("/", h.RootInfo)

	// Apply middleware chain
	handler := middleware.Chain(
		middleware.Recovery(log),
		middleware.SecurityHeaders(),
		middleware.RequestSizeLimit(1024*1024), // 1MB limit
		middleware.Logging(log),
		middleware.Timeout(30*time.Second),
	)(mux)

	return handler
}
