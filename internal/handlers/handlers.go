// Package handlers provides HTTP request handlers
package handlers

import (
	"encoding/json"
	"fmt"
	"net/http"
	"time"

	"kong-hybrid-rate-limit-tiers-demo/internal/config"
	"kong-hybrid-rate-limit-tiers-demo/internal/logger"
)

// Service provides HTTP handlers with dependencies
type Service struct {
	config *config.Config
	logger *logger.Logger
}

// Response types
type HealthResponse struct {
	Status    string                 `json:"status"`
	Timestamp time.Time              `json:"timestamp"`
	Service   string                 `json:"service"`
	Version   string                 `json:"version,omitempty"`
	Checks    map[string]HealthCheck `json:"checks,omitempty"`
}

type HealthCheck struct {
	Status  string        `json:"status"`
	Message string        `json:"message,omitempty"`
	Latency time.Duration `json:"latency,omitempty"`
}

type ValidationError struct {
	Field   string `json:"field"`
	Message string `json:"message"`
}

type ErrorResponse struct {
	Error       string            `json:"error"`
	Message     string            `json:"message,omitempty"`
	RequestID   string            `json:"request_id,omitempty"`
	Validations []ValidationError `json:"validations,omitempty"`
}

// Header constants
const (
	HeaderAPIKey           = "X-API-Key"
	HeaderConsumerCustomID = "X-Consumer-Custom-ID"
	HeaderConsumerUsername = "X-Consumer-Username"
	HeaderRequestID        = "X-Request-ID"
)

// NewService creates a new handlers service
func NewService(cfg *config.Config, log *logger.Logger) *Service {
	return &Service{
		config: cfg,
		logger: log,
	}
}

// Health handles health check requests
func (s *Service) Health(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodGet {
		s.writeError(w, r, http.StatusMethodNotAllowed, "Method not allowed", nil)
		return
	}

	log := logger.FromContext(r.Context())

	response := HealthResponse{
		Status:    "healthy",
		Timestamp: time.Now().UTC(),
		Service:   "tier-demo-api",
		Version:   getVersion(),
		Checks:    make(map[string]HealthCheck),
	}

	log.Debug().
		Str("overall_status", response.Status).
		Msg("Health check completed")

	s.writeJSON(w, http.StatusOK, response)
}

// WhoAmI returns identity info injected by Kong (consumer headers).
func (s *Service) WhoAmI(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodGet {
		s.writeError(w, r, http.StatusMethodNotAllowed, "Method not allowed", nil)
		return
	}

	consumerUsername := r.Header.Get(HeaderConsumerUsername)
	consumerCustomID := r.Header.Get(HeaderConsumerCustomID)

	resp := map[string]interface{}{
		"service": "tier-demo-api",
		"consumer": map[string]string{
			"username":  consumerUsername,
			"custom_id": consumerCustomID,
		},
		"request": map[string]string{
			"request_id": s.getRequestID(r),
		},
		"timestamp": time.Now().UTC(),
	}
	s.writeJSON(w, http.StatusOK, resp)
}

// Hello is a tiny endpoint to use for rate-limit testing loops.
func (s *Service) Hello(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodGet {
		s.writeError(w, r, http.StatusMethodNotAllowed, "Method not allowed", nil)
		return
	}

	resp := map[string]interface{}{
		"message":   "hello",
		"timestamp": time.Now().UTC(),
	}
	s.writeJSON(w, http.StatusOK, resp)
}

// RootInfo handles GET / - service information
func (s *Service) RootInfo(w http.ResponseWriter, r *http.Request) {
	if r.URL.Path != "/" {
		http.NotFound(w, r)
		return
	}

	info := map[string]interface{}{
		"service": "tier-demo-api",
		"message": "Sample API behind Kong Gateway (hybrid) used for tiered rate limiting demos",
		"version": getVersion(),
		"endpoints": []string{
			"GET /health, /api/health",
			"GET /whoami, /api/whoami",
			"GET /hello, /api/hello",
		},
		"timestamp": time.Now().UTC(),
	}

	s.writeJSON(w, http.StatusOK, info)
}

// Helper methods

func (s *Service) getRequestID(r *http.Request) string {
	if requestID := r.Header.Get(HeaderRequestID); requestID != "" {
		return requestID
	}
	return fmt.Sprintf("req-%d", time.Now().UnixNano())
}

func (s *Service) writeJSON(w http.ResponseWriter, status int, data interface{}) {
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(status)

	if err := json.NewEncoder(w).Encode(data); err != nil {
		s.logger.LogError(err, "Failed to encode JSON response")
	}
}

func (s *Service) writeError(w http.ResponseWriter, r *http.Request, status int, message string, validations []ValidationError) {
	requestID := s.getRequestID(r)

	response := ErrorResponse{
		Error:       http.StatusText(status),
		Message:     message,
		RequestID:   requestID,
		Validations: validations,
	}

	log := logger.FromContext(r.Context())
	log.Debug().
		Int("status_code", status).
		Str("error_message", message).
		Msg("Error response sent")

	s.writeJSON(w, status, response)
}

// getVersion returns the application version (could be set via build flags)
func getVersion() string {
	// In a real application, this would be set at build time
	return "1.0.0"
}
