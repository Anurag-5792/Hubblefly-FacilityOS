-- HF102 effective primary projection. Forward candidate ONLY.
-- Execute as the existing canonical photo-table owner, after the existing
-- item-version/photo source, before the QR/media gateway admission.
BEGIN;
DO $STOP_HF102_PRIMARY$ BEGIN RAISE EXCEPTION 'HF102_PRIMARY_INSTALLATION_NOT_ADMITTED'; END $STOP_HF102_PRIMARY$;
-- Preserve all immutable original associations and revocation records.
-- Replace the old uniqueness rule (which counted revoked links forever)
-- with an exact current projection protected by a primary key.
LOCK TABLE hft.item_version_photo_link,hft.item_version_photo_link_revocation IN SHARE ROW EXCLUSIVE MODE;
CREATE TABLE hft.item_version_current_primary(
 legal_entity_id text NOT NULL,item_code text NOT NULL,version_code text NOT NULL,media_id uuid NOT NULL,
 PRIMARY KEY(legal_entity_id,item_code,version_code),
 FOREIGN KEY(legal_entity_id,item_code,version_code,media_id)
 REFERENCES hft.item_version_photo_link(legal_entity_id,item_code,version_code,media_id)
);
INSERT INTO hft.item_version_current_primary
 SELECT l.legal_entity_id,l.item_code,l.version_code,l.media_id
 FROM hft.item_version_photo_link l
 WHERE l.active AND l.photo_role='PRIMARY' AND NOT EXISTS(
  SELECT 1 FROM hft.item_version_photo_link_revocation r
  WHERE (r.legal_entity_id,r.item_code,r.version_code,r.media_id)=(l.legal_entity_id,l.item_code,l.version_code,l.media_id));
CREATE FUNCTION hft.hf102_primary_link_v1() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
 SET search_path=pg_catalog,pg_temp AS $fn$
BEGIN
 IF NEW.active AND NEW.photo_role='PRIMARY' THEN
  INSERT INTO hft.item_version_current_primary VALUES(NEW.legal_entity_id,NEW.item_code,NEW.version_code,NEW.media_id);
 END IF;
 RETURN NEW;
END $fn$;
CREATE FUNCTION hft.hf102_primary_revoke_v1() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
 SET search_path=pg_catalog,pg_temp AS $fn$
BEGIN
 DELETE FROM hft.item_version_current_primary
 WHERE (legal_entity_id,item_code,version_code,media_id)=(NEW.legal_entity_id,NEW.item_code,NEW.version_code,NEW.media_id);
 RETURN NEW;
END $fn$;
CREATE TRIGGER hf102_current_primary_insert AFTER INSERT ON hft.item_version_photo_link FOR EACH ROW EXECUTE FUNCTION hft.hf102_primary_link_v1();
CREATE TRIGGER hf102_current_primary_revoke AFTER INSERT ON hft.item_version_photo_link_revocation FOR EACH ROW EXECUTE FUNCTION hft.hf102_primary_revoke_v1();
ALTER TABLE hft.item_version_photo_link ENABLE ALWAYS TRIGGER hf102_current_primary_insert;
ALTER TABLE hft.item_version_photo_link_revocation ENABLE ALWAYS TRIGGER hf102_current_primary_revoke;
REVOKE ALL ON FUNCTION hft.hf102_primary_link_v1(),hft.hf102_primary_revoke_v1() FROM PUBLIC;
REVOKE ALL ON hft.item_version_current_primary FROM PUBLIC;
-- Projection uniqueness is in place before replacing obsolete index.
DROP INDEX hft.item_version_one_active_primary_v1;
COMMIT;
