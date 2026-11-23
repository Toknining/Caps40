# Place info (pictures and office hours)

When a place is tapped on the Campus Map, the app shows its picture and the
details written here, above "Set as starting point" and "Set as destination".

## Add a picture

1. Put the photo in `images/`, e.g. `images/cics_dean_office.jpg`
   (JPG or PNG; about 900 px wide is plenty).
2. Write its file name in that place's `"image"` in `place_info.json`.

## Fill in the details

Every office is already listed in `place_info.json`. Fill in what you know;
anything left empty is simply not shown.

```json
{
  "id": "untitled_2",
  "name": "CICS Dean Office",
  "floor": "5F",
  "image": "cics_dean_office.jpg",
  "days": "Monday to Friday",
  "hours": ["8:00 AM – 12:00 PM", "1:00 PM – 5:00 PM"],
  "lunch_break": "12:00 PM – 1:00 PM",
  "contact": "",
  "note": "Please observe office hours."
}
```

- `id` and `name` say which place it is (copy them from `campus_graph.json`).
  The app matches by `id` first, then by `name`, so a renamed place keeps its
  info as long as the id stays the same.
- `floor` is only there to help you find the entry; the app ignores it.
- Any other place (a lab, the library, a classroom) can get info too: add an
  entry with its `id` and `name`.

After changing anything here, fully restart the app (`R` in `flutter run`).
