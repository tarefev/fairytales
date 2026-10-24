package api

import (
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"mime"
	"net/http"
	"strings"
	"unicode/utf8"

	"github.com/tarefev/fairytales/server/internal/recognize"
)

// What a person can reasonably send in one go.
const (
	maxTextRunes = 2000
	maxImages    = 5
	maxImageSize = 4 << 20
	maxBody      = 24 << 20
)

type recognizeResponse struct {
	Answer recognize.Answer `json:"answer"`
	Meta   meta             `json:"meta"`
}

type meta struct {
	Model        string `json:"model"`
	InputTokens  int    `json:"inputTokens"`
	OutputTokens int    `json:"outputTokens"`
	Milliseconds int64  `json:"ms"`
	Images       int    `json:"images"`
}

func (s *Server) recognize(writer http.ResponseWriter, request *http.Request) {
	input, err := readInput(writer, request)
	if err != nil {
		s.log.Warn("bad request", "error", err, "contentType", request.Header.Get("Content-Type"))
		writeError(writer, http.StatusBadRequest, err.Error())
		return
	}

	context, cancel := contextWithTimeout(request, s.timeout)
	defer cancel()

	result, err := s.model.Recognize(context, input)
	if err != nil {
		// The reason goes to our logs; the app only learns that it didn't work.
		s.log.Error("recognize", "error", err, "model", s.model.Name())
		writeError(writer, http.StatusBadGateway, "the model could not be reached")
		return
	}
	recognize.Check(&result.Answer)

	s.log.Info("recognized",
		"model", result.Model,
		"kind", string(result.Answer.Kind),
		"items", len(result.Answer.Items),
		"images", len(input.Images),
		"inputTokens", result.InputTokens,
		"outputTokens", result.OutputTokens,
		"ms", result.Took.Milliseconds(),
		"notes", result.Answer.Notes,
	)
	writeJSON(writer, http.StatusOK, recognizeResponse{
		Answer: result.Answer,
		Meta: meta{
			Model:        result.Model,
			InputTokens:  result.InputTokens,
			OutputTokens: result.OutputTokens,
			Milliseconds: result.Took.Milliseconds(),
			Images:       len(input.Images),
		},
	})
}

// readInput takes either plain JSON, when there is only text, or a multipart form,
// when photos come along: base64 in JSON would make every photo a third bigger.
func readInput(writer http.ResponseWriter, request *http.Request) (recognize.Input, error) {
	request.Body = http.MaxBytesReader(writer, request.Body, maxBody)
	kind, _, err := mime.ParseMediaType(request.Header.Get("Content-Type"))
	if err == nil && strings.HasPrefix(kind, "multipart/") {
		return readForm(request)
	}

	var body struct {
		Text      string `json:"text"`
		LocalDate string `json:"localDate"`
	}
	if err := json.NewDecoder(request.Body).Decode(&body); err != nil {
		return recognize.Input{}, errors.New("the request is not readable")
	}
	return validated(recognize.Input{Text: body.Text, LocalDate: body.LocalDate})
}

func readForm(request *http.Request) (recognize.Input, error) {
	form, err := request.MultipartReader()
	if err != nil {
		return recognize.Input{}, fmt.Errorf("the request is not readable: %w", err)
	}
	input := recognize.Input{}
	for {
		part, err := form.NextPart()
		if errors.Is(err, io.EOF) {
			break
		}
		if err != nil {
			return recognize.Input{}, fmt.Errorf("the request is not readable: %w", err)
		}
		switch part.FormName() {
		case "text", "localDate":
			value, err := io.ReadAll(io.LimitReader(part, 8<<10))
			if err != nil {
				return recognize.Input{}, errors.New("the request is not readable")
			}
			if part.FormName() == "text" {
				input.Text = string(value)
			} else {
				input.LocalDate = string(value)
			}
		case "image":
			if len(input.Images) >= maxImages {
				return recognize.Input{}, fmt.Errorf("no more than %d photos at a time", maxImages)
			}
			image, err := io.ReadAll(io.LimitReader(part, maxImageSize+1))
			if err != nil {
				return recognize.Input{}, errors.New("the photo could not be read")
			}
			if len(image) > maxImageSize {
				return recognize.Input{}, errors.New("that photo is too big")
			}
			if len(image) > 0 {
				input.Images = append(input.Images, image)
			}
		}
		_ = part.Close()
	}
	return validated(input)
}

func validated(input recognize.Input) (recognize.Input, error) {
	input.Text = strings.TrimSpace(input.Text)
	if input.Text == "" && len(input.Images) == 0 {
		return input, errors.New("there is nothing to read")
	}
	if utf8.RuneCountInString(input.Text) > maxTextRunes {
		return input, errors.New("the text is too long")
	}
	return input, nil
}
