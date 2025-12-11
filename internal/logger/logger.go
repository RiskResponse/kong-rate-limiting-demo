package logger

import (
	"context"
	"io"
	"os"
	"time"

	"github.com/rs/zerolog"
)

// Logger wraps zerolog.Logger with additional context methods
type Logger struct {
	zerolog.Logger
}

// Config holds logger configuration
type Config struct {
	Level      string
	Format     string // "json" or "console"
	TimeFormat string
	Output     io.Writer
}

// New creates a new logger with the given configuration
func New(cfg Config) *Logger {
	// Set global log level
	level, err := zerolog.ParseLevel(cfg.Level)
	if err != nil {
		level = zerolog.InfoLevel
	}
	zerolog.SetGlobalLevel(level)

	// Configure time format
	if cfg.TimeFormat != "" {
		zerolog.TimeFieldFormat = cfg.TimeFormat
	} else {
		zerolog.TimeFieldFormat = time.RFC3339
	}

	var output io.Writer = os.Stdout
	if cfg.Output != nil {
		output = cfg.Output
	}

	var logger zerolog.Logger

	// Configure output format
	switch cfg.Format {
	case "console":
		logger = zerolog.New(zerolog.ConsoleWriter{
			Out:        output,
			TimeFormat: "15:04:05",
		}).With().Timestamp().Logger()
	default:
		logger = zerolog.New(output).With().Timestamp().Logger()
	}

	// Add caller information in debug mode
	if level <= zerolog.DebugLevel {
		logger = logger.With().Caller().Logger()
	}

	return &Logger{Logger: logger}
}

// NewDefault creates a logger with sensible defaults
func NewDefault() *Logger {
	return New(Config{
		Level:      getEnv("LOG_LEVEL", "info"),
		Format:     getEnv("LOG_FORMAT", "json"),
		TimeFormat: time.RFC3339,
	})
}

// WithRequestID adds request ID to the logger context
func (l *Logger) WithRequestID(requestID string) *Logger {
	return &Logger{Logger: l.With().Str("request_id", requestID).Logger()}
}

// WithOrgID adds organization ID to the logger context
func (l *Logger) WithOrgID(orgID string) *Logger {
	return &Logger{Logger: l.With().Str("org_id", orgID).Logger()}
}

// WithError adds error to the logger context
func (l *Logger) WithError(err error) *Logger {
	return &Logger{Logger: l.With().Err(err).Logger()}
}

// WithDuration adds duration to the logger context
func (l *Logger) WithDuration(d time.Duration) *Logger {
	return &Logger{Logger: l.With().Dur("duration", d).Logger()}
}

// WithFields adds multiple fields to the logger context
func (l *Logger) WithFields(fields map[string]interface{}) *Logger {
	ctx := l.With()
	for k, v := range fields {
		ctx = ctx.Interface(k, v)
	}
	return &Logger{Logger: ctx.Logger()}
}

// FromContext retrieves logger from context or returns default
func FromContext(ctx context.Context) *Logger {
	if l, ok := ctx.Value(loggerKey).(*Logger); ok {
		return l
	}
	return NewDefault()
}

// ToContext adds logger to context
func ToContext(ctx context.Context, logger *Logger) context.Context {
	return context.WithValue(ctx, loggerKey, logger)
}

// HTTP request logging helpers

// LogHTTPRequest logs an HTTP request with common fields
func (l *Logger) LogHTTPRequest(method, path, remoteAddr string, duration time.Duration, statusCode int) {
	l.Info().
		Str("method", method).
		Str("path", path).
		Str("remote_addr", remoteAddr).
		Dur("duration", duration).
		Int("status_code", statusCode).
		Msg("HTTP request completed")
}

// LogUpstreamRequest logs an upstream API request
func (l *Logger) LogUpstreamRequest(method, url string, duration time.Duration, statusCode int) {
	l.Info().
		Str("upstream_method", method).
		Str("upstream_url", url).
		Dur("upstream_duration", duration).
		Int("upstream_status", statusCode).
		Msg("Upstream request completed")
}

// LogSecretAccess logs secret manager access
func (l *Logger) LogSecretAccess(secretName string, cached bool) {
	l.Debug().
		Str("secret_name", secretName).
		Bool("cached", cached).
		Msg("Secret accessed")
}

// Error logging helpers

// LogError logs an error with context
func (l *Logger) LogError(err error, msg string, fields ...map[string]interface{}) {
	event := l.Error().Err(err)
	for _, field := range fields {
		for k, v := range field {
			event = event.Interface(k, v)
		}
	}
	event.Msg(msg)
}

// LogFatal logs a fatal error and exits
func (l *Logger) LogFatal(err error, msg string) {
	l.Fatal().Err(err).Msg(msg)
}

// Private types and helpers

type contextKey string

const loggerKey contextKey = "logger"

func getEnv(key, defaultValue string) string {
	if value := os.Getenv(key); value != "" {
		return value
	}
	return defaultValue
}

// Global logger instance for backwards compatibility
var globalLogger = NewDefault()

// Global logging functions for convenience
func Info() *zerolog.Event {
	return globalLogger.Info()
}

func Debug() *zerolog.Event {
	return globalLogger.Debug()
}

func Error() *zerolog.Event {
	return globalLogger.Error()
}

func Warn() *zerolog.Event {
	return globalLogger.Warn()
}

func Fatal() *zerolog.Event {
	return globalLogger.Fatal()
}

func SetGlobalLogger(logger *Logger) {
	globalLogger = logger
}
