package recognize

import (
	"strings"
	"testing"
)

func number(value float64) *float64 { return &value }
func text(value string) *string     { return &value }

func TestPortionIsRecomputedWhenItDoesNotMatchPer100(t *testing.T) {
	// The classic slip: a litre of kvass gets the per-100 figure as its portion.
	answer := Answer{
		Kind: KindFood,
		Items: []Item{{
			Type:        ItemFood,
			Name:        "Kvass",
			Milliliters: number(1000),
			Per100:      &Nutrients{Energy: number(40), Protein: number(0.2), Carbs: number(9)},
			Portion:     &Nutrients{Energy: number(40), Protein: number(0.2), Carbs: number(9)},
		}},
	}
	Check(&answer)

	item := answer.Items[0]
	if item.Portion.Energy == nil || *item.Portion.Energy != 400 {
		t.Fatalf("portion energy = %v, want 400", item.Portion.Energy)
	}
	if *item.Portion.Carbs != 90 {
		t.Fatalf("portion carbs = %v, want 90", *item.Portion.Carbs)
	}
	if len(answer.Notes) == 0 {
		t.Fatal("the fix should leave a note")
	}
}

func TestPortionIsFilledInFromPer100(t *testing.T) {
	answer := Answer{
		Kind: KindFood,
		Items: []Item{{
			Type:   ItemFood,
			Name:   "Oatmeal",
			Grams:  number(250),
			Per100: &Nutrients{Energy: number(128), Protein: number(3.6)},
		}},
	}
	Check(&answer)

	item := answer.Items[0]
	if *item.Portion.Energy != 320 {
		t.Fatalf("portion energy = %v, want 320", *item.Portion.Energy)
	}
	if *item.Portion.Protein != 9 {
		t.Fatalf("portion protein = %v, want 9", *item.Portion.Protein)
	}
}

func TestPer100IsWorkedOutFromThePortion(t *testing.T) {
	answer := Answer{
		Kind: KindFood,
		Items: []Item{{
			Type:    ItemFood,
			Name:    "Pepperoni pizza",
			Grams:   number(200),
			Portion: &Nutrients{Energy: number(532)},
		}},
	}
	Check(&answer)

	item := answer.Items[0]
	if *item.Per100.Energy != 266 {
		t.Fatalf("per100 energy = %v, want 266", *item.Per100.Energy)
	}
	if item.Per100.Source == nil || *item.Per100.Source != SourceEst {
		t.Fatalf("source = %v, want est", item.Per100.Source)
	}
}

func TestAgreeingNumbersAreLeftAlone(t *testing.T) {
	answer := Answer{
		Kind: KindFood,
		Items: []Item{{
			Type:    ItemFood,
			Name:    "Chicken breast",
			Grams:   number(150),
			Per100:  &Nutrients{Energy: number(165), Source: sourceOf(SourceLabel)},
			Portion: &Nutrients{Energy: number(248)}, // 247.5 rounded by the model
		}},
	}
	Check(&answer)

	if *answer.Items[0].Portion.Energy != 248 {
		t.Fatalf("portion energy = %v, want it untouched", *answer.Items[0].Portion.Energy)
	}
	if *answer.Items[0].Per100.Source != SourceLabel {
		t.Fatal("a label must stay a label")
	}
	if len(answer.Notes) != 0 {
		t.Fatalf("nothing to fix, got notes: %v", answer.Notes)
	}
}

func TestSupplementsCarryNoCalories(t *testing.T) {
	answer := Answer{
		Kind: KindFood,
		Items: []Item{{
			Type:    ItemMed,
			Name:    "Vitamin D",
			Dose:    text("2000 IU"),
			Grams:   number(1),
			Portion: &Nutrients{Energy: number(5)},
		}},
	}
	Check(&answer)

	item := answer.Items[0]
	if item.Portion != nil || item.Grams != nil {
		t.Fatal("a tablet is not food")
	}
	if *item.Dose != "2000 IU" {
		t.Fatalf("dose = %v, want it kept", item.Dose)
	}
}

func TestItemsThatMakeNoSenseAreDropped(t *testing.T) {
	answer := Answer{
		Kind: KindFood,
		Items: []Item{
			{Type: ItemFood, Name: "  "},
			{Type: "workout", Name: "Running"},
			{Type: ItemFood, Name: "Rice", Grams: number(200), Per100: &Nutrients{Energy: number(130)}},
		},
	}
	Check(&answer)

	if len(answer.Items) != 1 || answer.Items[0].Name != "Rice" {
		t.Fatalf("items = %v, want only the rice", answer.Items)
	}
	dropped := 0
	for _, note := range answer.Notes {
		if strings.Contains(note, "dropped") {
			dropped++
		}
	}
	if dropped != 2 {
		t.Fatalf("notes = %v, want one per dropped item", answer.Notes)
	}
}

func TestImpossibleNumbersAreCleared(t *testing.T) {
	answer := Answer{
		Kind: KindFood,
		Items: []Item{{
			Type:   ItemFood,
			Name:   "Butter",
			Grams:  number(-10),
			Per100: &Nutrients{Energy: number(1500), Protein: number(-3)},
		}},
	}
	Check(&answer)

	item := answer.Items[0]
	if item.Grams != nil {
		t.Fatal("a negative weight is not a weight")
	}
	if item.Per100.Energy != nil {
		t.Fatal("1500 kcal per 100 g is impossible")
	}
	if item.Per100.Protein != nil {
		t.Fatal("negative protein is not protein")
	}
}

func TestFoodWithoutItemsBecomesNothing(t *testing.T) {
	answer := Answer{Kind: KindFood}
	Check(&answer)
	if answer.Kind != KindNothing {
		t.Fatalf("kind = %v, want nothing", answer.Kind)
	}
}

func sourceOf(source Source) *Source { return &source }
