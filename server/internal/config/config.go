// Package config reads what the server needs from the environment.
// Secrets never live in the repository: on the machine they come from /etc/fairytales/env.
package config

import (
	"os"
	"time"
)

// Config is everything the server needs to start.
type Config struct {
	// Addr is where to listen. Caddy sits in front and holds the certificate,
	// so by default we only listen on the loopback.
	Addr string
	// OpenAIKey never appears in logs or answers. It may be empty while the machine
	// is being set up: the server still starts, and says so on the one request that
	// needs it, rather than refusing to run at all.
	OpenAIKey string
	Model     string
	// Token, when set, must arrive as "Authorization: Bearer <token>".
	// It keeps strangers from spending our model budget.
	Token          string
	RequestTimeout time.Duration
}

// Load reads the environment.
func Load() Config {
	return Config{
		Addr:           value("FAIRYTALES_ADDR", "127.0.0.1:8080"),
		OpenAIKey:      os.Getenv("OPENAI_API_KEY"),
		Model:          value("FAIRYTALES_MODEL", "gpt-5.1"),
		Token:          os.Getenv("FAIRYTALES_TOKEN"),
		RequestTimeout: 90 * time.Second,
	}
}

// HasModel says whether the server can ask a model anything at all.
func (c Config) HasModel() bool {
	return c.OpenAIKey != ""
}

func value(name, fallback string) string {
	if set := os.Getenv(name); set != "" {
		return set
	}
	return fallback
}
