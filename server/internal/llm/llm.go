// Package llm is the one place the game talks to Claude.
package llm

import (
	"context"
	"fmt"
	"strings"
	"time"

	"github.com/anthropics/anthropic-sdk-go/v2"
	"github.com/anthropics/anthropic-sdk-go/v2/option"
)

// DefaultModel is the model for everything unless MUD_MODEL names another.
const DefaultModel = "claude-opus-5-5"

type Client struct {
	c     anthropic.Client
	Model string
}

// New reads ANTHROPIC_API_KEY from the environment.
func New(model string) *Client {
	if model == "" {
		model = DefaultModel
	}
	return &Client{
		c:     anthropic.NewClient(option.WithRequestTimeout(30*time.Minute), option.WithMaxRetries(2)),
		Model: model,
	}
}

type Usage struct {
	In, Out, CacheWrite, CacheRead int64
}

func (u *Usage) Add(o Usage) {
	u.In += o.In
	u.Out += o.Out
	u.CacheWrite += o.CacheWrite
	u.CacheRead += o.CacheRead
}

// Dollars is the cost at Claude Opus 5.5 list prices: $4 in, $20 out, cache write 1h $8, cache read $0.20 per million.
func (u Usage) Dollars() float64 {
	return (float64(u.In)*4 + float64(u.Out)*20 + float64(u.CacheWrite)*8 + float64(u.CacheRead)*0.2) / 1e6
}

func (u Usage) String() string {
	return fmt.Sprintf("in %d, out %d, cache write %d, cache read %d, ~$%.2f", u.In, u.Out, u.CacheWrite, u.CacheRead, u.Dollars())
}

// Request is one call. Schema, when set, makes the answer JSON of that shape.
type Request struct {
	System    []anthropic.BetaTextBlockParam
	Messages  []anthropic.BetaMessageParam
	Schema    map[string]any
	Effort    anthropic.BetaOutputConfigEffort
	MaxTokens int64
	OnText    func(string) // optional: called with each piece of text as it streams
}

// Ask streams one request and returns the text of the answer.
func (c *Client) Ask(ctx context.Context, r Request) (string, Usage, error) {
	if r.MaxTokens == 0 {
		r.MaxTokens = 64000
	}
	if r.Effort == "" {
		r.Effort = anthropic.BetaOutputConfigEffortMedium
	}
	params := anthropic.BetaMessageNewParams{
		Model:        anthropic.Model(c.Model),
		MaxTokens:    r.MaxTokens,
		System:       r.System,
		Messages:     r.Messages,
		OutputConfig: anthropic.BetaOutputConfigParam{Effort: r.Effort},
		// If a safety classifier declines, let the API re-run the request on the model it recommends.
		Fallbacks: anthropic.BetaFallbacksParamOfDefault(),
		Betas:     []anthropic.AnthropicBeta{anthropic.AnthropicBetaServerSideFallback2026_07_01},
	}
	if r.Schema != nil {
		params.OutputConfig.Format = anthropic.BetaJSONOutputFormatParam{Schema: r.Schema}
	}
	stream := c.c.Beta.Messages.NewStreaming(ctx, params)
	msg := anthropic.BetaMessage{}
	for stream.Next() {
		ev := stream.Current()
		if err := msg.Accumulate(ev); err != nil {
			return "", Usage{}, err
		}
		if r.OnText != nil {
			if d, ok := ev.AsAny().(anthropic.BetaRawContentBlockDeltaEvent); ok {
				if t, ok := d.Delta.AsAny().(anthropic.BetaTextDelta); ok {
					r.OnText(t.Text)
				}
			}
		}
	}
	if err := stream.Err(); err != nil {
		return "", Usage{}, err
	}
	u := Usage{msg.Usage.InputTokens, msg.Usage.OutputTokens, msg.Usage.CacheCreationInputTokens, msg.Usage.CacheReadInputTokens}
	switch msg.StopReason {
	case anthropic.BetaStopReasonRefusal:
		return "", u, fmt.Errorf("the model declined (%s)", msg.StopDetails.Category)
	case anthropic.BetaStopReasonMaxTokens:
		return "", u, fmt.Errorf("the answer was cut at max_tokens (%d)", r.MaxTokens)
	}
	var text strings.Builder
	for _, block := range msg.Content {
		if t, ok := block.AsAny().(anthropic.BetaTextBlock); ok {
			text.WriteString(t.Text)
		}
	}
	return text.String(), u, nil
}

// Cached marks a system block for the 1-hour prompt cache.
func Cached(text string) anthropic.BetaTextBlockParam {
	return anthropic.BetaTextBlockParam{Text: text, CacheControl: anthropic.BetaCacheControlEphemeralParam{TTL: anthropic.BetaCacheControlEphemeralTTLTTL1h}}
}
