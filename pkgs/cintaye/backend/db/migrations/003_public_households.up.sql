-- Browsing/searching recipes no longer requires auth or household
-- membership, so the per-user "show other households" escape hatch is
-- obsolete — the household filter in the UI replaces it.
ALTER TABLE users DROP COLUMN show_other_households;
