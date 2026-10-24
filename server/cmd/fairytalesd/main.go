// Command fairytalesd serves the Fairytales app: for now, recognition of what a person ate.
package main

import (
	"context"
	"errors"
	"log/slog"
	"net/http"
	"os"
	"os/signal"
	"syscall"
	"time"

	"github.com/tarefev/fairytales/server/internal/api"
	"github.com/tarefev/fairytales/server/internal/config"
	"github.com/tarefev/fairytales/server/internal/recognize"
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
	server := &http.Server{
		Addr:              settings.Addr,
		Handler:           api.New(model, settings.Token, settings.RequestTimeout, log).Handler(),
		ReadHeaderTimeout: 10 * time.Second,
		ReadTimeout:       30 * time.Second,
		WriteTimeout:      settings.RequestTimeout + 30*time.Second,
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
	shutdown, cancel := context.WithTimeout(context.Background(), 20*time.Second)
	defer cancel()
	if err := server.Shutdown(shutdown); err != nil {
		log.Error("shutdown", "error", err)
	}
}
