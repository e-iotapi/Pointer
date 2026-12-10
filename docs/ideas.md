Ideas, not current behaviour. Built features are documented in `docs/topics/`, not here.

# Pointer: unbuilt ideas

## Initial data import: LLM-estimated ratings (later)

The first import batch (`tools/course_reviews_out/`, gitignored) has no star ratings or yes/no "would take".
Later: estimate stars and "would take" from the review text with an LLM, store and label them as estimates,
leave low-confidence ones unrated, and let the owner spot-check first. Never import `user_id` or `pr_no`.

## Timetable generator (deferred)

The owner publishes the semester's full timetable. CDCs are added automatically by degree and current
semester; the student sees the electives that clash with nothing and adds them; once they finalise the
semester, the electives list disappears. The week view is designed so this is a state on top of it (same
grid, blocks and class sheet).
