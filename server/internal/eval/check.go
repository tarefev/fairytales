package eval

import (
	"fmt"
	"strconv"
	"strings"

	"github.com/tarefev/fairytales/server/internal/recognize"
)

// Check says what the answer got wrong. An empty result means it passed.
func Check(expect Expect, answer recognize.Answer) []string {
	var wrong []string

	if expect.Kind != "" && string(answer.Kind) != expect.Kind {
		wrong = append(wrong, fmt.Sprintf("kind is %q, expected %q", answer.Kind, expect.Kind))
	}
	if expect.Items != nil && !expect.Items.Holds(float64(len(answer.Items))) {
		wrong = append(wrong, fmt.Sprintf("%d items, expected %s", len(answer.Items), expect.Items))
	}
	if expect.Answer && (answer.Answer == nil || strings.TrimSpace(answer.Answer.Text) == "") {
		wrong = append(wrong, "no answer to the question")
	}

	for _, wanted := range expect.Contains {
		item := find(answer.Items, wanted.Name)
		if item == nil {
			wrong = append(wrong, fmt.Sprintf("nothing called %q", wanted.Name))
			continue
		}
		wrong = append(wrong, checkItem(wanted, *item)...)
	}
	return wrong
}

func find(items []recognize.Item, name string) *recognize.Item {
	name = strings.ToLower(name)
	for index := range items {
		if strings.Contains(strings.ToLower(items[index].Name), name) {
			return &items[index]
		}
	}
	return nil
}

func checkItem(wanted ItemExpect, item recognize.Item) []string {
	var wrong []string
	label := func(format string, arguments ...any) {
		wrong = append(wrong, item.Name+": "+fmt.Sprintf(format, arguments...))
	}

	if wanted.Type != "" && string(item.Type) != wanted.Type {
		label("type is %q, expected %q", item.Type, wanted.Type)
	}
	if wanted.Quantity != "" {
		quantity := strings.ToLower(text(item.Quantity))
		if !strings.Contains(quantity, strings.ToLower(wanted.Quantity)) {
			label("quantity is %q, expected it to mention %q", quantity, wanted.Quantity)
		}
	}
	if wanted.Count != nil {
		count, ok := leadingNumber(text(item.Quantity))
		switch {
		case !ok:
			label("quantity %q has no number, expected %s", text(item.Quantity), wanted.Count)
		case !wanted.Count.Holds(count):
			label("quantity is %q, expected a count of %s", text(item.Quantity), wanted.Count)
		}
	}
	checkNumber(&wrong, label, "grams", wanted.Grams, item.Grams)
	checkNumber(&wrong, label, "millilitres", wanted.Milliliters, item.Milliliters)
	if portion := item.Portion; portion != nil {
		checkNumber(&wrong, label, "energy", wanted.Energy, portion.Energy)
		checkNumber(&wrong, label, "alcohol", wanted.Alcohol, portion.Alcohol)
		checkNumber(&wrong, label, "caffeine", wanted.Caffeine, portion.Caffeine)
	} else if wanted.Energy != nil || wanted.Alcohol != nil || wanted.Caffeine != nil {
		label("no numbers at all")
	}

	if wanted.NoEnergy && item.Portion != nil && item.Portion.Energy != nil && *item.Portion.Energy > 0 {
		label("has %v kcal, expected none", *item.Portion.Energy)
	}
	if wanted.Dose != "" && !strings.Contains(text(item.Dose), wanted.Dose) {
		label("dose is %q, expected it to mention %q", text(item.Dose), wanted.Dose)
	}
	if wanted.Relative != "" && text(item.When.Relative) != wanted.Relative {
		label("relative day is %q, expected %q", text(item.When.Relative), wanted.Relative)
	}
	if wanted.Date != "" && text(item.When.Date) != wanted.Date {
		label("date is %q, expected %q", text(item.When.Date), wanted.Date)
	}
	if wanted.Time != "" && text(item.When.Time) != wanted.Time {
		label("time is %q, expected %q", text(item.When.Time), wanted.Time)
	}
	if wanted.NoTime && item.When.Time != nil {
		label("invented the time %q", *item.When.Time)
	}
	return wrong
}

func checkNumber(wrong *[]string, label func(string, ...any), name string, wanted *Range, actual *float64) {
	if wanted == nil {
		return
	}
	if actual == nil {
		label("no %s, expected %s", name, wanted)
		return
	}
	if !wanted.Holds(*actual) {
		label("%s is %v, expected %s", name, *actual, wanted)
	}
}

func text(value *string) string {
	if value == nil {
		return ""
	}
	return *value
}

// leadingNumber reads the count at the start of "3 pieces" or "1.5 cups".
func leadingNumber(quantity string) (float64, bool) {
	fields := strings.Fields(quantity)
	if len(fields) == 0 {
		return 0, false
	}
	number, err := strconv.ParseFloat(strings.TrimSuffix(fields[0], ","), 64)
	if err != nil {
		return 0, false
	}
	return number, true
}
