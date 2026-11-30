// Command fairytalesd serves the Fairytales app: for now, recognition of what a person ate.
package main

import (
	"context"
	"errors"
	"log/slog"
	"net/http"
	"os"
	"os/signal"
	"path/filepath"
	"syscall"
	"time"

	"github.com/tarefev/fairytales/server/internal/api"
	"github.com/tarefev/fairytales/server/internal/config"
	"github.com/tarefev/fairytales/server/internal/game"
	"github.com/tarefev/fairytales/server/internal/llm"
	"github.com/tarefev/fairytales/server/internal/recognize"
	"github.com/tarefev/fairytales/server/internal/speak"
	"github.com/tarefev/fairytales/server/internal/transcribe"
)

func main() {
	log := slog.New(slog.NewJSONHandler(os.Stdout, &slog.HandlerOptions{Level: slog.LevelInfo}))

	settings := config.Load()
	if !settings.HasModel() {
		// The machine can be up before the key is: say so once, plainly.
		log.Warn("no model key yet, recognition will refuse until OPENAI_API_KEY is set")
	}

	model := recognize.OpenAI{
		Key:    settings.OpenAIKey,
		Model:  settings.Model,
		Client: &http.Client{Timeout: settings.RequestTimeout},
	}
	handler := api.New(model, settings.Token, settings.RequestTimeout, log)
	if settings.AnthropicKey == "" {
		log.Warn("no ANTHROPIC_API_KEY, the game is off")
	} else if bible, err := game.Load(settings.GameWorld); err != nil {
		log.Error("the game world did not load, the game is off", "world", settings.GameWorld, "error", err)
	} else {
		engine := game.NewEngine(bible, llm.New(settings.GameModel), game.Store{Dir: settings.StateDir}, log)
		handler.WithGame(engine)
		log.Info("game on", "world", settings.GameWorld, "characters", len(bible.Characters), "hero", bible.Hero.Name, "state", settings.StateDir)
	}
	if settings.HasModel() {
		handler.WithVoice(
			transcribe.OpenAI{Key: settings.OpenAIKey, Model: settings.TranscribeModel, Client: &http.Client{Timeout: settings.RequestTimeout}},
			transcribe.LiveOpenAI{Key: settings.OpenAIKey, Model: settings.LiveModel},
			speak.Cached{
				Speaker: speak.OpenAI{Key: settings.OpenAIKey, Model: settings.SpeechModel, Voice: settings.Voice, Client: &http.Client{Timeout: 3 * time.Minute}},
				Dir:     filepath.Join(settings.StateDir, "speech"),
			},
		)
		log.Info("voice on", "transcribe", settings.TranscribeModel, "live", settings.LiveModel, "speech", settings.SpeechModel, "voice", settings.Voice)
	}
	server := &http.Server{
		Addr:              settings.Addr,
		Handler:           handler.Handler(),
		ReadHeaderTimeout: 10 * time.Second,
		ReadTimeout:       30 * time.Second,
		WriteTimeout:      5 * time.Minute, // a game move after a long absence takes two calls to the model
		IdleTimeout:       60 * time.Second,
	}

	stop := make(chan os.Signal, 1)
	signal.Notify(stop, syscall.SIGINT, syscall.SIGTERM)

	go func() {
		log.Info("listening", "addr", settings.Addr, "model", settings.Model, "token", settings.Token != "", "modelKey", settings.HasModel())
		if err := server.ListenAndServe(); err != nil && !errors.Is(err, http.ErrServerClosed) {
			log.Error("stopped", "error", err)
			os.Exit(1)
		}
	}()

	<-stop
	log.Info("shutting down")
	// A move in flight takes 20–40 s; let it finish and save before the restart (systemd waits 90 s).
	shutdown, cancel := context.WithTimeout(context.Background(), 80*time.Second)
	defer cancel()
	if err := server.Shutdown(shutdown); err != nil {
		log.Error("shutdown", "error", err)
	}
}
