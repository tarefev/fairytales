// Package config reads what the server needs from the environment.
// Secrets never live in the repository: on the machine they come from /etc/fairytales/env.
package config

import (
	"errors"
	"os"
	"time"
)

// Config is everything the server needs to start.
type Config struct {
	// Addr is where to listen. Caddy sits in front and holds the certificate,
	// so by default we only listen on the loopback.
	Addr string
	// OpenAIKey never appears in logs or answers.
	OpenAIKey string
	Model     string
	// Token, when set, must arrive as "Authorization: Bearer <token>".
	// It keeps strangers from spending our model budget.
	Token          string
	RequestTimeout time.Duration
}

// Load reads the environment and says what is missing.
func Load() (Config, error) {
	config := Config{
		Addr:           value("FAIRYTALES_ADDR", "127.0.0.1:8080"),
		OpenAIKey:      os.Getenv("OPENAI_API_KEY"),
		Model:          value("FAIRYTALES_MODEL", "gpt-5.1"),
		Token:          os.Getenv("FAIRYTALES_TOKEN"),
		RequestTimeout: 90 * time.Second,
	}
	if config.OpenAIKey == "" {
		return config, errors.New("OPENAI_API_KEY is not set")
	}
	return config, nil
}

func value(name, fallback string) string {
	if set := os.Getenv(name); set != "" {
		return set
	}
	return fallback
}
