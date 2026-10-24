package eval

import (
	"encoding/json"
	"strings"
	"testing"

	"github.com/tarefev/fairytales/server/internal/recognize"
)

func numberOf(value float64) *float64 { return &value }
func stringOf(value string) *string   { return &value }

func answerWithPizza() recognize.Answer {
	return recognize.Answer{
		Kind: recognize.KindFood,
		Items: []recognize.Item{{
			Type:     recognize.ItemFood,
			Name:     "Pepperoni pizza",
			Quantity: stringOf("2 slices"),
			Grams:    numberOf(214),
			Portion:  &recognize.Nutrients{Energy: numberOf(570)},
			When:     recognize.When{Relative: stringOf("last_night")},
		}},
	}
}

func TestAGoodAnswerPasses(t *testing.T) {
	expect := Expect{
		Kind:  "food",
		Items: &Range{1, 1},
		Contains: []ItemExpect{{
			Name: "pizza", Quantity: "slice", Count: &Range{2, 2},
			Grams: &Range{150, 300}, Energy: &Range{400, 700},
			Relative: "last_night", NoTime: true,
		}},
	}
	if wrong := Check(expect, answerWithPizza()); len(wrong) != 0 {
		t.Fatalf("expected a pass, got %v", wrong)
	}
}

func TestEachKindOfMistakeIsNamed(t *testing.T) {
	cases := map[string]struct {
		expect Expect
		says   string
	}{
		"wrong kind":      {Expect{Kind: "question"}, "kind"},
		"wrong count":     {Expect{Contains: []ItemExpect{{Name: "pizza", Count: &Range{3, 3}}}}, "count"},
		"missing item":    {Expect{Contains: []ItemExpect{{Name: "salad"}}}, "nothing called"},
		"weight off":      {Expect{Contains: []ItemExpect{{Name: "pizza", Grams: &Range{500, 900}}}}, "grams"},
		"too many items":  {Expect{Items: &Range{2, 5}}, "items"},
		"no alcohol":      {Expect{Contains: []ItemExpect{{Name: "pizza", Alcohol: &Range{1, 5}}}}, "alcohol"},
		"invented a time": {Expect{Contains: []ItemExpect{{Name: "pizza", Time: "20:00"}}}, "time"},
	}
	for name, test := range cases {
		t.Run(name, func(t *testing.T) {
			wrong := Check(test.expect, answerWithPizza())
			if len(wrong) == 0 {
				t.Fatal("expected a failure")
			}
			if !strings.Contains(strings.Join(wrong, " "), test.says) {
				t.Fatalf("failure %v does not mention %q", wrong, test.says)
			}
		})
	}
}

func TestARangeReadsBothShapes(t *testing.T) {
	var single, pair Range
	if err := json.Unmarshal([]byte("3"), &single); err != nil || !single.Holds(3) || single.Holds(4) {
		t.Fatalf("single number: %v %v", single, err)
	}
	if err := json.Unmarshal([]byte("[2, 4]"), &pair); err != nil || !pair.Holds(4) || pair.Holds(5) {
		t.Fatalf("pair: %v %v", pair, err)
	}
}
