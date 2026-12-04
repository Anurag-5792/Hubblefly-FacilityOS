-- Prospective canonical item description, no retained installation authority.
-- Existing items remain NULL until independently verified descriptions are
-- approved through the P3 signed V2 CREATE/EDIT contract. No invented names.
BEGIN;
DO $STOP_HF109_ITEM_DESCRIPTION$ BEGIN
 RAISE EXCEPTION 'HF109_ITEM_DESCRIPTION_INSTALLATION_NOT_ADMITTED';
END $STOP_HF109_ITEM_DESCRIPTION$;
ALTER TABLE hft.item ADD COLUMN description text
 CHECK(description IS NULL OR
 (length(description) BETWEEN 1 AND 160 AND description=btrim(description)
  AND description !~ '[[:cntrl:]]'));
COMMIT;
