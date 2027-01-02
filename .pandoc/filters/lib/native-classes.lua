-- native-classes.lua — The heading classes Pandoc honors on its own
--
-- The closed-vocabulary check admits them (shortcuts/vocabulary.lua), no
-- project shortcut may take one's name, and a shortcut's `classes:` may add one
-- (shortcuts/names.lua). `unnumbered` keeps a heading out of the numbering and
-- `unlisted` an unnumbered one out of the contents. Pandoc's writers read both,
-- so each holds however it arrives.
--
-- Pandoc's classes for text, `smallcaps`, `underline`, `ul` and `mark`, aren't
-- here: a system shortcut fronts each, which gives it a div form.
--
-- MANUAL LIST — Pandoc exposes no machine-readable native-class registry, so
-- this is hand-curated and revisited only reactively: when a newer Pandoc adds
-- a class an author uses, the closed-vocabulary check warns (errors under a
-- strict build) — the cue to add it here. Returns a set, as handlers.classes
-- does.

return {
  unlisted = true,
  unnumbered = true,
}
