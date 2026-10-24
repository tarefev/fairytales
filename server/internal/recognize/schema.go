package recognize

// answerSchema is the JSON schema the model must follow. OpenAI's strict mode
// requires every property to be listed in "required" and no extra properties,
// so anything optional is nullable instead of missing.
var answerSchema = map[string]any{
	"type":                 "object",
	"additionalProperties": false,
	"required":             []string{"schema", "kind", "items", "answer"},
	"properties": map[string]any{
		"schema": map[string]any{"type": "integer", "description": "Always " + itoa(SchemaVersion)},
		"kind": map[string]any{
			"type": "string",
			"enum": []string{string(KindFood), string(KindQuestion), string(KindNothing)},
		},
		"answer": map[string]any{
			"type":                 []string{"object", "null"},
			"additionalProperties": false,
			"required":             []string{"text", "confident"},
			"properties": map[string]any{
				"text":      map[string]any{"type": "string"},
				"confident": map[string]any{"type": "boolean"},
			},
		},
		"items": map[string]any{
			"type": "array",
			"items": map[string]any{
				"type":                 "object",
				"additionalProperties": false,
				"required": []string{
					"type", "name", "emoji", "key", "quantity", "grams", "milliliters",
					"per100", "portion", "dose", "when",
				},
				"properties": map[string]any{
					"type": map[string]any{
						"type": "string",
						"enum": []string{string(ItemFood), string(ItemMed)},
					},
					"name":        map[string]any{"type": "string"},
					"emoji":       nullableString("One emoji that fits the food"),
					"key":         nullableString("Grouping key: latte/oat, pizza/pepperoni"),
					"quantity":    nullableString("What the person said: 2 slices, 1 cup, 250 g"),
					"grams":       nullableNumber("Whole portion in grams, for food"),
					"milliliters": nullableNumber("Whole portion in millilitres, for drinks"),
					"dose":        nullableString("Dose of a supplement or medicine: 1 capsule, 2000 IU"),
					"per100":      nutrientsSchema(true),
					"portion":     nutrientsSchema(false),
					"when": map[string]any{
						"type":                 "object",
						"additionalProperties": false,
						"required":             []string{"relative", "date", "time"},
						"properties": map[string]any{
							"relative": map[string]any{
								"type":        []string{"string", "null"},
								"enum":        []any{"today", "yesterday", "day_before_yesterday", "this_morning", "last_night", nil},
								"description": "A day named in words, counted from the person's today",
							},
							"date": nullableString("A date the person named, as 2026-09-12"),
							"time": nullableString("A clock time the person named, as 20:30"),
						},
					},
				},
			},
		},
	},
}

func nutrientsSchema(withSource bool) map[string]any {
	required := []string{"energy", "protein", "fat", "carbs", "fiber", "water", "caffeine", "alcohol"}
	properties := map[string]any{
		"energy":   nullableNumber("Kilocalories"),
		"protein":  nullableNumber("Grams"),
		"fat":      nullableNumber("Grams"),
		"carbs":    nullableNumber("Grams"),
		"fiber":    nullableNumber("Grams"),
		"water":    nullableNumber("Millilitres that count towards hydration"),
		"caffeine": nullableNumber("Milligrams"),
		"alcohol":  nullableNumber("Grams of pure alcohol"),
	}
	if withSource {
		required = append(required, "source")
		properties["source"] = map[string]any{
			"type":        []any{"string", "null"},
			"enum":        []any{string(SourceLabel), string(SourceEst), nil},
			"description": "label only when the numbers were actually read off a label",
		}
	}
	return map[string]any{
		"type":                 []string{"object", "null"},
		"additionalProperties": false,
		"required":             required,
		"properties":           properties,
	}
}

func nullableString(description string) map[string]any {
	return map[string]any{"type": []string{"string", "null"}, "description": description}
}

func nullableNumber(description string) map[string]any {
	return map[string]any{"type": []string{"number", "null"}, "description": description}
}

func itoa(value int) string {
	if value == 0 {
		return "0"
	}
	digits := ""
	for value > 0 {
		digits = string(rune('0'+value%10)) + digits
		value /= 10
	}
	return digits
}
