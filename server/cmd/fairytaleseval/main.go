// Command fairytaleseval runs the shared examples through a model and reports what it gets
// wrong, how long it takes and how many tokens it costs.
//
//	OPENAI_API_KEY=… go run ./cmd/fairytaleseval -cases ../shared/ai/text-cases.json -model gpt-5.1
package main

import (
	"context"
	"flag"
	"fmt"
	"net/http"
	"os"
	"sort"
	"sync"
	"time"

	"github.com/tarefev/fairytales/server/internal/eval"
	"github.com/tarefev/fairytales/server/internal/recognize"
)

func main() {
	cases := flag.String("cases", "../shared/ai/text-cases.json", "file of examples to run")
	model := flag.String("model", "gpt-5.1", "model to ask")
	runs := flag.Int("runs", 1, "how many times to run each case, to see how steady the answers are")
	parallel := flag.Int("parallel", 4, "how many calls at once")
	verbose := flag.Bool("verbose", false, "print the answer for every case, not only failures")
	flag.Parse()

	key := os.Getenv("OPENAI_API_KEY")
	if key == "" {
		fmt.Fprintln(os.Stderr, "OPENAI_API_KEY is not set")
		os.Exit(2)
	}
	suite, err := eval.Load(*cases)
	if err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(2)
	}

	client := recognize.OpenAI{Key: key, Model: *model, Client: &http.Client{Timeout: 3 * time.Minute}}
	results := run(client, suite, *runs, *parallel)

	failed := report(suite, results, *verbose)
	if failed > 0 {
		os.Exit(1)
	}
}

type result struct {
	caseID string
	wrong  []string
	err    error
	tokens recognize.Result
}

func run(client recognize.Model, suite eval.Suite, runs, parallel int) []result {
	type job struct {
		example eval.Case
	}
	jobs := make(chan job)
	results := make(chan result)

	var workers sync.WaitGroup
	for range parallel {
		workers.Add(1)
		go func() {
			defer workers.Done()
			for job := range jobs {
				context, cancel := context.WithTimeout(context.Background(), 3*time.Minute)
				answer, err := client.Recognize(context, recognize.Input{
					Text:      job.example.Text,
					LocalDate: job.example.LocalDate,
				})
				cancel()
				if err != nil {
					results <- result{caseID: job.example.ID, err: err}
					continue
				}
				recognize.Check(&answer.Answer)
				results <- result{
					caseID: job.example.ID,
					wrong:  eval.Check(job.example.Expect, answer.Answer),
					tokens: answer,
				}
			}
		}()
	}

	go func() {
		for range runs {
			for _, example := range suite.Cases {
				jobs <- job{example: example}
			}
		}
		close(jobs)
		workers.Wait()
		close(results)
	}()

	var all []result
	for result := range results {
		all = append(all, result)
	}
	return all
}

func report(suite eval.Suite, results []result, verbose bool) int {
	byCase := map[string][]result{}
	for _, result := range results {
		byCase[result.caseID] = append(byCase[result.caseID], result)
	}

	rules := map[string]string{}
	for _, example := range suite.Cases {
		rules[example.ID] = example.Rule
	}

	failedCases := 0
	var inputTokens, outputTokens int
	var took time.Duration
	var calls int

	ids := make([]string, 0, len(byCase))
	for id := range byCase {
		ids = append(ids, id)
	}
	sort.Strings(ids)

	for _, id := range ids {
		runs := byCase[id]
		passed := 0
		for _, run := range runs {
			if run.err == nil && len(run.wrong) == 0 {
				passed++
			}
			if run.err == nil {
				inputTokens += run.tokens.InputTokens
				outputTokens += run.tokens.OutputTokens
				took += run.tokens.Took
				calls++
			}
		}
		if passed == len(runs) {
			if verbose {
				fmt.Printf("✓ %s\n", id)
			}
			continue
		}
		failedCases++
		fmt.Printf("✗ %s (%d of %d runs passed)\n", id, passed, len(runs))
		if rule := rules[id]; rule != "" {
			fmt.Printf("    rule: %s\n", rule)
		}
		for _, run := range runs {
			if run.err != nil {
				fmt.Printf("    error: %v\n", run.err)
				continue
			}
			for _, wrong := range run.wrong {
				fmt.Printf("    %s\n", wrong)
			}
		}
	}

	fmt.Printf("\n%d of %d cases passed", len(byCase)-failedCases, len(byCase))
	if calls > 0 {
		fmt.Printf(" · %d calls · %d input tokens (%d each) · %d output · %.1fs each",
			calls, inputTokens, inputTokens/calls, outputTokens, (took / time.Duration(calls)).Seconds())
	}
	fmt.Println()
	return failedCases
}
