// Package recognize turns what a person wrote about their food into diary items,
// by asking a model and checking what comes back.
package recognize

// SchemaVersion is the version of the answer contract the app and the server agree on.
// See docs/recognition.md.
const SchemaVersion = 1

// Kind is what the input turned out to be.
type Kind string

const (
	// KindFood means the person is logging what they ate.
	KindFood Kind = "food"
	// KindQuestion means they are asking about food instead of logging it.
	KindQuestion Kind = "question"
	// KindNothing means there is neither food nor a question.
	KindNothing Kind = "nothing"
)

// ItemType is what a single item is. The app skips types it doesn't know,
// so new ones can appear without breaking installed apps.
type ItemType string

const (
	// ItemFood is something eaten or drunk.
	ItemFood ItemType = "food"
	// ItemMed is a supplement or medicine: never counted as calories.
	ItemMed ItemType = "med"
)

// Source says where the per-100 numbers came from.
type Source string

const (
	// SourceLabel means the numbers were read off a label or a nutrition table.
	SourceLabel Source = "label"
	// SourceEst means they were estimated from the look of the food.
	SourceEst Source = "est"
)

// Answer is the whole reply to one input.
type Answer struct {
	Schema int      `json:"schema"`
	Kind   Kind     `json:"kind"`
	Items  []Item   `json:"items"`
	Answer *Reply   `json:"answer"`
	Notes  []string `json:"notes,omitempty"` // what the server fixed; for logs and the eval set
}

// Reply is the text shown when the person asked a question.
type Reply struct {
	Text      string `json:"text"`
	Confident bool   `json:"confident"`
}

// Item is one line of the diary.
type Item struct {
	Type  ItemType `json:"type"`
	Name  string   `json:"name"`
	Emoji *string  `json:"emoji"`
	// Key groups the same food across days: "latte/oat", "pizza/pepperoni".
	Key *string `json:"key"`
	// Quantity is what the person said, in their own words: "2 slices", "1 cup", "250 g".
	Quantity *string `json:"quantity"`
	// Grams and Milliliters measure the whole portion; drinks use millilitres, food grams.
	Grams       *float64 `json:"grams"`
	Milliliters *float64 `json:"milliliters"`
	// Per100 is per 100 g, or per 100 ml when the portion is measured in millilitres.
	Per100  *Nutrients `json:"per100"`
	Portion *Nutrients `json:"portion"`
	// Dose is the amount of a supplement or medicine: "1 capsule", "2000 IU".
	Dose *string `json:"dose"`
	When When    `json:"when"`
}

// Nutrients holds what a portion, or 100 g of it, gives.
// A nil value means unknown; zero means zero.
type Nutrients struct {
	Energy   *float64 `json:"energy"`   // kilocalories
	Protein  *float64 `json:"protein"`  // grams
	Fat      *float64 `json:"fat"`      // grams
	Carbs    *float64 `json:"carbs"`    // grams
	Fiber    *float64 `json:"fiber"`    // grams
	Water    *float64 `json:"water"`    // millilitres towards hydration
	Caffeine *float64 `json:"caffeine"` // milligrams
	Alcohol  *float64 `json:"alcohol"`  // grams of pure alcohol
	Source   *Source  `json:"source"`   // only meaningful for per-100 numbers
}

// When is what the model heard about the time. It never works out dates itself:
// the app turns this into a day and a time, using the 05:00 boundary and the time zone.
type When struct {
	Relative *string `json:"relative"` // today, yesterday, day_before_yesterday, last_night
	Date     *string `json:"date"`     // 2026-09-12
	Time     *string `json:"time"`     // 20:30
}
