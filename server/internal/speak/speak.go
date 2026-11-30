// Package speak reads the story aloud: a piece of text in, the narrator's voice out as MP3.
package speak

import (
	"bytes"
	"context"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"os"
	"path/filepath"
	"strings"
)

// Instructions tell the voice model how to read: an old storyteller, not a news anchor.
const Instructions = "Ты — сказитель. Читаешь по-русски древний эпос в переводе Жуковского: " +
	"неспешно, торжественно, с ясной дикцией и живым выражением, с паузами между картинами. " +
	"Реплики героев произноси чуть иначе, чем повествование, по их характеру: надменный жених, " +
	"мудрая богиня, робкая рабыня. Ударения: Одиссе́й, Телема́х, Пенело́па, Антино́й, Евма́й, Евриме́д."

// maxPiece keeps each request under the model's input limit; longer text is read in pieces.
const maxPiece = 3500

// Speaker turns text into speech.
type Speaker interface {
	Speak(ctx context.Context, text string) ([]byte, error)
}

// OpenAI talks to the speech endpoint.
type OpenAI struct {
	Key, Model, Voice string
	Client            *http.Client
	URL               string // empty means OpenAI's own; tests point it at a local server
}

// Speak reads the text, piece by piece at paragraph breaks; MP3 pieces simply follow each other.
func (o OpenAI) Speak(ctx context.Context, text string) ([]byte, error) {
	var out bytes.Buffer
	for _, piece := range pieces(text, maxPiece) {
		audio, err := o.speakPiece(ctx, piece)
		if err != nil {
			return nil, err
		}
		out.Write(audio)
	}
	return out.Bytes(), nil
}

func (o OpenAI) speakPiece(ctx context.Context, text string) ([]byte, error) {
	body, _ := json.Marshal(map[string]string{
		"model": o.Model, "voice": o.Voice, "input": text,
		"instructions": Instructions, "response_format": "mp3",
	})
	url := o.URL
	if url == "" {
		url = "https://api.openai.com/v1/audio/speech"
	}
	request, err := http.NewRequestWithContext(ctx, http.MethodPost, url, bytes.NewReader(body))
	if err != nil {
		return nil, err
	}
	request.Header.Set("Authorization", "Bearer "+o.Key)
	request.Header.Set("Content-Type", "application/json")
	client := o.Client
	if client == nil {
		client = http.DefaultClient
	}
	response, err := client.Do(request)
	if err != nil {
		return nil, fmt.Errorf("call the voice model: %w", err)
	}
	defer response.Body.Close()
	audio, err := io.ReadAll(io.LimitReader(response.Body, 32<<20))
	if err != nil {
		return nil, fmt.Errorf("read the voice: %w", err)
	}
	if response.StatusCode != http.StatusOK {
		return nil, fmt.Errorf("voice model returned %s: %s", response.Status, strings.TrimSpace(string(audio[:min(len(audio), 300)])))
	}
	return audio, nil
}

// pieces splits text at paragraph breaks, then at sentence ends, so no piece is longer than limit runes.
func pieces(text string, limit int) []string {
	var out []string
	var current strings.Builder
	flush := func() {
		if strings.TrimSpace(current.String()) != "" {
			out = append(out, strings.TrimSpace(current.String()))
		}
		current.Reset()
	}
	for _, paragraph := range strings.Split(text, "\n") {
		for _, sentence := range sentences(paragraph) {
			if current.Len() > 0 && len([]rune(current.String()))+len([]rune(sentence)) > limit {
				flush()
			}
			current.WriteString(sentence)
		}
		current.WriteString("\n")
	}
	flush()
	return out
}

func sentences(paragraph string) []string {
	var out []string
	start := 0
	runes := []rune(paragraph)
	for i, r := range runes {
		if (r == '.' || r == '!' || r == '?' || r == '…') && (i+1 == len(runes) || runes[i+1] == ' ') {
			out = append(out, string(runes[start:i+1]))
			start = i + 1
		}
	}
	if start < len(runes) {
		out = append(out, string(runes[start:]))
	}
	return out
}

// Cached keeps what was read on disk by the text it was read from, so the same story is paid for once.
type Cached struct {
	Speaker Speaker
	Dir     string
}

func (c Cached) Speak(ctx context.Context, text string) ([]byte, error) {
	sum := sha256.Sum256([]byte(text))
	path := filepath.Join(c.Dir, hex.EncodeToString(sum[:16])+".mp3")
	if audio, err := os.ReadFile(path); err == nil && len(audio) > 0 {
		return audio, nil
	}
	audio, err := c.Speaker.Speak(ctx, text)
	if err != nil {
		return nil, err
	}
	if err := os.MkdirAll(c.Dir, 0o750); err == nil {
		tmp := path + ".tmp"
		if os.WriteFile(tmp, audio, 0o640) == nil {
			_ = os.Rename(tmp, path)
		}
	}
	return audio, nil
}
