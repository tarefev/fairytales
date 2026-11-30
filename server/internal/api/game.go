package api

import (
	"context"
	"encoding/json"
	"net/http"
	"strconv"
	"strings"
	"time"

	"github.com/tarefev/fairytales/server/internal/game"
)

// One player for now: the owner. Several players will need a login of their own.
const player = "main"

// gameTimeout covers a move of the master plus, after a long absence, a move of the world.
const gameTimeout = 4 * time.Minute

// WithGame turns the game endpoints on.
func (s *Server) WithGame(e *game.Engine) *Server {
	s.game = e
	return s
}

func (s *Server) gameOpen(writer http.ResponseWriter, request *http.Request) {
	if s.game == nil {
		writeError(writer, http.StatusServiceUnavailable, "the game is not set up on this server")
		return
	}
	after, _ := strconv.Atoi(request.URL.Query().Get("after"))
	ctx, cancel := context.WithTimeout(request.Context(), gameTimeout)
	defer cancel()
	view, err := s.game.Open(ctx, player, after)
	if err != nil {
		s.log.Error("game open", "error", err)
		writeError(writer, http.StatusBadGateway, "the world did not answer, try again")
		return
	}
	writeJSON(writer, http.StatusOK, view)
}

func (s *Server) gameAct(writer http.ResponseWriter, request *http.Request) {
	if s.game == nil {
		writeError(writer, http.StatusServiceUnavailable, "the game is not set up on this server")
		return
	}
	var body struct {
		Text string `json:"text"`
	}
	if err := json.NewDecoder(http.MaxBytesReader(writer, request.Body, 4096)).Decode(&body); err != nil || strings.TrimSpace(body.Text) == "" {
		writeError(writer, http.StatusBadRequest, "say what you do")
		return
	}
	ctx, cancel := context.WithTimeout(request.Context(), gameTimeout)
	defer cancel()
	view, err := s.game.Act(ctx, player, strings.TrimSpace(body.Text))
	if err != nil {
		s.log.Error("game act", "error", err)
		writeError(writer, http.StatusBadGateway, "the master is silent, try again")
		return
	}
	writeJSON(writer, http.StatusOK, view)
}
