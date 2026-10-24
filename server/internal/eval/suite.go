// Package eval runs the shared set of examples through a model and says what it got wrong.
// The cases live in shared/ai and are meant to be run by every implementation.
package eval

import (
	"encoding/json"
	"fmt"
	"os"
	"strconv"
)

// Suite is one file of cases.
type Suite struct {
	Description string `json:"description"`
	Cases       []Case `json:"cases"`
}

// Case is one thing a person could type, and what a good answer looks like.
type Case struct {
	ID string `json:"id"`
	// Rule says which rule this case guards, so a failure explains itself.
	Rule      string `json:"rule"`
	Text      string `json:"text"`
	LocalDate string `json:"localDate"`
	Expect    Expect `json:"expect"`
}

// Expect is what must be true of the answer. Anything left out isn't checked.
type Expect struct {
	Kind     string       `json:"kind"`
	Items    *Range       `json:"items"`
	Contains []ItemExpect `json:"contains"`
	// Answer means the reply to a question must carry some text.
	Answer bool `json:"answer"`
}

// ItemExpect is an item that must be there, found by a word in its name.
type ItemExpect struct {
	Name string `json:"name"`
	Type string `json:"type"`
	// Quantity is a word that must appear in what the person's amount was called.
	Quantity    string `json:"quantity"`
	Count       *Range `json:"count"`
	Grams       *Range `json:"grams"`
	Milliliters *Range `json:"milliliters"`
	Energy      *Range `json:"energy"`
	Alcohol     *Range `json:"alcohol"`
	Caffeine    *Range `json:"caffeine"`
	Relative    string `json:"relative"`
	Date        string `json:"date"`
	Time        string `json:"time"`
	// NoTime means the model must not invent a clock time.
	NoTime bool `json:"noTime"`
	// NoEnergy means this is not food and carries no calories.
	NoEnergy bool   `json:"noEnergy"`
	Dose     string `json:"dose"`
}

// Range is what a number may be. A single number in the file means exactly that.
type Range struct {
	Min, Max float64
}

// UnmarshalJSON reads both 3 and [2, 4].
func (r *Range) UnmarshalJSON(data []byte) error {
	var pair []float64
	if err := json.Unmarshal(data, &pair); err == nil {
		if len(pair) != 2 {
			return fmt.Errorf("a range needs two numbers, got %d", len(pair))
		}
		r.Min, r.Max = pair[0], pair[1]
		return nil
	}
	var exact float64
	if err := json.Unmarshal(data, &exact); err != nil {
		return fmt.Errorf("a range is a number or two numbers: %w", err)
	}
	r.Min, r.Max = exact, exact
	return nil
}

// Holds says whether a value is inside the range.
func (r Range) Holds(value float64) bool {
	return value >= r.Min && value <= r.Max
}

func (r Range) String() string {
	if r.Min == r.Max {
		return trim(r.Min)
	}
	return trim(r.Min) + "–" + trim(r.Max)
}

func trim(value float64) string {
	return strconv.FormatFloat(value, 'f', -1, 64)
}

// Load reads a file of cases.
func Load(path string) (Suite, error) {
	data, err := os.ReadFile(path)
	if err != nil {
		return Suite{}, err
	}
	var suite Suite
	if err := json.Unmarshal(data, &suite); err != nil {
		return Suite{}, fmt.Errorf("%s: %w", path, err)
	}
	return suite, nil
}
