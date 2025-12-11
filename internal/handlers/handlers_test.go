package handlers

import (
	"net/http"
	"net/http/httptest"
	"testing"

	"kong-hybrid-rate-limit-tiers-demo/internal/config"
	"kong-hybrid-rate-limit-tiers-demo/internal/logger"
)

func TestHealthHandler(t *testing.T) {
	// Create test dependencies
	cfg := &config.Config{}

	log := logger.NewDefault()
	service := NewService(cfg, log)

	// Create test request
	req := httptest.NewRequest(http.MethodGet, "/health", nil)
	w := httptest.NewRecorder()

	// Execute
	service.Health(w, req)

	// Verify - health check should work even with some checks failing
	if w.Code != http.StatusOK {
		t.Errorf("Expected status 200, got %d", w.Code)
	}

	contentType := w.Header().Get("Content-Type")
	if contentType != "application/json" {
		t.Errorf("Expected JSON content type, got %s", contentType)
	}
}

func TestRootInfo(t *testing.T) {
	// Create test dependencies
	cfg := &config.Config{}
	log := logger.NewDefault()

	service := NewService(cfg, log)

	// Create test request
	req := httptest.NewRequest(http.MethodGet, "/", nil)
	w := httptest.NewRecorder()

	// Execute
	service.RootInfo(w, req)

	// Verify
	if w.Code != http.StatusOK {
		t.Errorf("Expected status 200, got %d", w.Code)
	}

	contentType := w.Header().Get("Content-Type")
	if contentType != "application/json" {
		t.Errorf("Expected JSON content type, got %s", contentType)
	}
}

func TestWhoAmI(t *testing.T) {
	cfg := &config.Config{}
	log := logger.NewDefault()

	service := NewService(cfg, log)

	req := httptest.NewRequest(http.MethodGet, "/whoami", nil)
	req.Header.Set("X-Consumer-Username", "free-trial")
	req.Header.Set("X-Consumer-Custom-ID", "tier_free_trial")
	w := httptest.NewRecorder()

	service.WhoAmI(w, req)

	if w.Code != http.StatusOK {
		t.Errorf("Expected status 200, got %d", w.Code)
	}

	contentType := w.Header().Get("Content-Type")
	if contentType != "application/json" {
		t.Errorf("Expected JSON content type, got %s", contentType)
	}
}
