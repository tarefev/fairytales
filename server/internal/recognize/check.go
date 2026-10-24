package recognize

import (
	"fmt"
	"math"
	"strings"
)

// Limits on what a single item can plausibly be.
const (
	maxPortion      = 20000 // grams or millilitres
	maxEnergyPer100 = 900   // pure fat is about 900 kcal per 100 g
	// How far the portion may drift from per-100 × weight before we recompute it.
	allowedDrift = 0.2
)

// Check fixes what models get wrong in predictable ways and writes down what it changed.
// The notes are for our logs and the eval set, not for the person.
func Check(answer *Answer) {
	answer.Schema = SchemaVersion
	answer.Notes = nil

	switch answer.Kind {
	case KindFood, KindQuestion, KindNothing:
	default:
		answer.note("unknown kind %q", answer.Kind)
		answer.Kind = KindFood
	}

	kept := answer.Items[:0]
	for index := range answer.Items {
		item := &answer.Items[index]
		if reason := checkItem(item, answer); reason != "" {
			answer.note("item %d dropped: %s", index+1, reason)
			continue
		}
		kept = append(kept, *item)
	}
	answer.Items = kept

	if answer.Kind == KindFood && len(answer.Items) == 0 {
		answer.Kind = KindNothing
	}
	if answer.Kind != KindQuestion {
		answer.Answer = nil
	}
}

func checkItem(item *Item, answer *Answer) string {
	item.Name = strings.TrimSpace(item.Name)
	if item.Name == "" {
		return "no name"
	}
	switch item.Type {
	case ItemMed:
		// A tablet is never food: no calories, no weight.
		item.Per100, item.Portion, item.Grams, item.Milliliters = nil, nil, nil, nil
		return ""
	case ItemFood:
	default:
		return fmt.Sprintf("unknown type %q", item.Type)
	}

	// A drink is measured in millilitres, food in grams; never both.
	if item.Grams != nil && item.Milliliters != nil {
		item.Grams = nil
		answer.note("%s: both grams and millilitres, kept millilitres", item.Name)
	}
	weight := item.Grams
	if weight == nil {
		weight = item.Milliliters
	}
	if weight != nil && (*weight <= 0 || *weight > maxPortion || math.IsNaN(*weight)) {
		answer.note("%s: weight %.0f makes no sense", item.Name, *weight)
		item.Grams, item.Milliliters, weight = nil, nil, nil
	}

	dropImpossible(item.Per100, item.Name, answer)
	dropImpossible(item.Portion, item.Name, answer)
	if item.Per100 != nil && item.Per100.Source == nil {
		estimated := SourceEst
		item.Per100.Source = &estimated
	}
	if item.Per100 != nil && item.Per100.Energy != nil && *item.Per100.Energy > maxEnergyPer100 {
		answer.note("%s: %.0f kcal per 100 is impossible", item.Name, *item.Per100.Energy)
		item.Per100.Energy = nil
	}

	if weight == nil || *weight == 0 {
		return ""
	}
	share := *weight / 100
	switch {
	case item.Per100 != nil && item.Portion == nil:
		item.Portion = scale(item.Per100, share)
		answer.note("%s: portion worked out from the per-100 numbers", item.Name)
	case item.Per100 != nil && item.Portion != nil:
		// The classic slip: the per-100 number is put into the portion, and a litre of
		// kvass becomes 40 kcal instead of 400.
		expected := scale(item.Per100, share)
		if drifted(item.Portion.Energy, expected.Energy) {
			answer.note("%s: portion did not match the per-100 numbers, recomputed", item.Name)
			item.Portion = mergePortion(item.Portion, expected)
		}
	case item.Per100 == nil && item.Portion != nil && share > 0:
		item.Per100 = scale(item.Portion, 1/share)
		estimated := SourceEst
		item.Per100.Source = &estimated
		answer.note("%s: per-100 numbers worked out from the portion", item.Name)
	}
	return ""
}

// drifted says whether a number is far enough from what it should be to be a mistake.
func drifted(actual, expected *float64) bool {
	if actual == nil || expected == nil {
		return false
	}
	gap := math.Abs(*actual - *expected)
	return gap > math.Max(allowedDrift*math.Abs(*expected), 5)
}

// mergePortion keeps whatever the model measured directly and takes the rest from the
// recomputed numbers: water, caffeine and alcohol don't follow from calories.
func mergePortion(actual, expected *Nutrients) *Nutrients {
	merged := *expected
	merged.Water = actual.Water
	merged.Caffeine = actual.Caffeine
	merged.Alcohol = actual.Alcohol
	return &merged
}

func scale(nutrients *Nutrients, factor float64) *Nutrients {
	if nutrients == nil {
		return nil
	}
	scaled := Nutrients{
		Energy:   multiply(nutrients.Energy, factor),
		Protein:  multiply(nutrients.Protein, factor),
		Fat:      multiply(nutrients.Fat, factor),
		Carbs:    multiply(nutrients.Carbs, factor),
		Fiber:    multiply(nutrients.Fiber, factor),
		Water:    multiply(nutrients.Water, factor),
		Caffeine: multiply(nutrients.Caffeine, factor),
		Alcohol:  multiply(nutrients.Alcohol, factor),
	}
	return &scaled
}

func multiply(value *float64, factor float64) *float64 {
	if value == nil {
		return nil
	}
	scaled := math.Round(*value*factor*100) / 100
	return &scaled
}

// dropImpossible clears values that cannot be true, such as negative calories.
func dropImpossible(nutrients *Nutrients, name string, answer *Answer) {
	if nutrients == nil {
		return
	}
	for label, value := range map[string]**float64{
		"energy":   &nutrients.Energy,
		"protein":  &nutrients.Protein,
		"fat":      &nutrients.Fat,
		"carbs":    &nutrients.Carbs,
		"fiber":    &nutrients.Fiber,
		"water":    &nutrients.Water,
		"caffeine": &nutrients.Caffeine,
		"alcohol":  &nutrients.Alcohol,
	} {
		if *value != nil && (math.IsNaN(**value) || math.IsInf(**value, 0) || **value < 0) {
			answer.note("%s: %s was %v", name, label, **value)
			*value = nil
		}
	}
}

func (a *Answer) note(format string, arguments ...any) {
	a.Notes = append(a.Notes, fmt.Sprintf(format, arguments...))
}
