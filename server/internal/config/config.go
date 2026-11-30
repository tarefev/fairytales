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
	// AnthropicKey is for the game master (Claude). Without it the game endpoints refuse.
	AnthropicKey string
	// GameWorld is the prepared world to play, GameModel the Claude model, StateDir where games are saved.
	GameWorld string
	GameModel string
	StateDir  string
	// Voice, on OpenAI: Claude's API has no speech. TranscribeModel writes a recording down
	// cleanly, LiveModel while it is spoken, SpeechModel and Voice read the story aloud.
	TranscribeModel string
	LiveModel       string
	SpeechModel     string
	Voice           string
}

// Load reads the environment.
func Load() Config {
	return Config{
		Addr:            value("FAIRYTALES_ADDR", "127.0.0.1:8080"),
		OpenAIKey:       os.Getenv("OPENAI_API_KEY"),
		Model:           value("FAIRYTALES_MODEL", "gpt-5.1"),
		Token:           os.Getenv("FAIRYTALES_TOKEN"),
		RequestTimeout:  90 * time.Second,
		AnthropicKey:    os.Getenv("ANTHROPIC_API_KEY"),
		GameWorld:       value("FAIRYTALES_WORLD", "odyssey"),
		GameModel:       os.Getenv("FAIRYTALES_GAME_MODEL"),
		StateDir:        value("STATE_DIRECTORY", "state"),
		TranscribeModel: value("FAIRYTALES_TRANSCRIBE_MODEL", "gpt-transcribe"),
		LiveModel:       value("FAIRYTALES_LIVE_MODEL", "gpt-live-transcribe"),
		SpeechModel:     value("FAIRYTALES_SPEECH_MODEL", "gpt-4o-mini-tts"),
		Voice:           value("FAIRYTALES_VOICE", "onyx"),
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
