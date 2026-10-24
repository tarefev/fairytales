package recognize

import (
	"bytes"
	"context"
	_ "embed"
	"encoding/base64"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"strings"
	"time"
)

//go:embed prompts/food.en.txt
var foodPrompt string

// Input is what we know about one thing a person sent.
type Input struct {
	Text string
	// Images are photos of the food, already small: the phone shrinks them before sending.
	Images [][]byte
	// LocalDate ("2026-09-20") only helps the model put a named date like "12 September"
	// in the right year. Working out days is the app's job, not the model's.
	LocalDate string
}

// Result is one answer with what it cost.
type Result struct {
	Answer       Answer
	Model        string
	InputTokens  int
	OutputTokens int
	Took         time.Duration
	// Raw is what the model actually returned, kept for the eval set and for debugging.
	Raw json.RawMessage
}

// Model is one provider. The interface exists so the eval set can run the same
// inputs through several of them.
type Model interface {
	Recognize(ctx context.Context, input Input) (Result, error)
	Name() string
}

// OpenAI talks to the Responses API.
type OpenAI struct {
	Key    string
	Model  string
	Client *http.Client
}

// Name is the model this client asks for.
func (o OpenAI) Name() string { return o.Model }

// Recognize asks the model and returns its answer, unchecked. Run Check on it.
func (o OpenAI) Recognize(ctx context.Context, input Input) (Result, error) {
	started := time.Now()
	body, err := json.Marshal(map[string]any{
		"model":        o.Model,
		"instructions": prompt(input),
		"input":        content(input),
		"text": map[string]any{
			"format": map[string]any{
				"type":   "json_schema",
				"name":   "fairytales_answer",
				"strict": true,
				"schema": answerSchema,
			},
		},
	})
	if err != nil {
		return Result{}, fmt.Errorf("build request: %w", err)
	}

	request, err := http.NewRequestWithContext(ctx, http.MethodPost, "https://api.openai.com/v1/responses", bytes.NewReader(body))
	if err != nil {
		return Result{}, fmt.Errorf("build request: %w", err)
	}
	request.Header.Set("Authorization", "Bearer "+o.Key)
	request.Header.Set("Content-Type", "application/json")

	client := o.Client
	if client == nil {
		client = http.DefaultClient
	}
	response, err := client.Do(request)
	if err != nil {
		return Result{}, fmt.Errorf("call the model: %w", err)
	}
	defer response.Body.Close()

	payload, err := io.ReadAll(io.LimitReader(response.Body, 4<<20))
	if err != nil {
		return Result{}, fmt.Errorf("read the answer: %w", err)
	}
	if response.StatusCode != http.StatusOK {
		return Result{}, fmt.Errorf("model returned %s: %s", response.Status, firstLine(payload))
	}

	var parsed struct {
		Model  string `json:"model"`
		Status string `json:"status"`
		Output []struct {
			Type    string `json:"type"`
			Content []struct {
				Type string `json:"type"`
				Text string `json:"text"`
			} `json:"content"`
		} `json:"output"`
		Usage struct {
			InputTokens  int `json:"input_tokens"`
			OutputTokens int `json:"output_tokens"`
		} `json:"usage"`
		IncompleteDetails *struct {
			Reason string `json:"reason"`
		} `json:"incomplete_details"`
	}
	if err := json.Unmarshal(payload, &parsed); err != nil {
		return Result{}, fmt.Errorf("read the answer: %w", err)
	}
	if parsed.IncompleteDetails != nil {
		return Result{}, fmt.Errorf("model stopped early: %s", parsed.IncompleteDetails.Reason)
	}

	text := ""
	for _, output := range parsed.Output {
		for _, content := range output.Content {
			if content.Type == "output_text" {
				text = content.Text
			}
		}
	}
	if strings.TrimSpace(text) == "" {
		return Result{}, fmt.Errorf("model returned no answer")
	}

	var answer Answer
	if err := json.Unmarshal([]byte(text), &answer); err != nil {
		return Result{}, fmt.Errorf("answer is not the shape we asked for: %w", err)
	}
	return Result{
		Answer:       answer,
		Model:        parsed.Model,
		InputTokens:  parsed.Usage.InputTokens,
		OutputTokens: parsed.Usage.OutputTokens,
		Took:         time.Since(started),
		Raw:          json.RawMessage(text),
	}, nil
}

// content is what the person sent: their words, and the photos when there are any.
func content(input Input) any {
	if len(input.Images) == 0 {
		return input.Text
	}
	parts := []any{}
	text := input.Text
	if strings.TrimSpace(text) == "" {
		text = "(no words, only the photo)"
	}
	parts = append(parts, map[string]any{"type": "input_text", "text": text})
	for _, image := range input.Images {
		parts = append(parts, map[string]any{
			"type":      "input_image",
			"image_url": "data:image/jpeg;base64," + base64.StdEncoding.EncodeToString(image),
			"detail":    "auto",
		})
	}
	return []any{map[string]any{"role": "user", "content": parts}}
}

func prompt(input Input) string {
	if input.LocalDate == "" {
		return foodPrompt
	}
	return foodPrompt + "\n\nThe person's local date today is " + input.LocalDate +
		". Use it only to put a date they named in the right year.\n"
}

func firstLine(payload []byte) string {
	text := strings.TrimSpace(string(payload))
	if index := strings.IndexByte(text, '\n'); index >= 0 {
		text = text[:index]
	}
	if len(text) > 300 {
		text = text[:300]
	}
	return text
}
