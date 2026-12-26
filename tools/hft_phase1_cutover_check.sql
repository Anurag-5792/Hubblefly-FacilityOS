-- Run on source and isolated restore at the same write cutoff. No changes.
-- Match the complete operational history, including test records. Never copy login sessions.
with legs as (
 select command_id,count(*) n,sum(qty_delta_micro) net
 from hft.stock_entry group by command_id
), totals as (
 select account_id,sum(qty_delta_micro) qty from hft.stock_entry
 where account_id is not null group by account_id
), accounts as (
 select * from hft.stock_account where account_kind='AVAILABLE' and qty_micro>0 and serial_key<>''
), registered as (
 select * from hft.serial_registry where state='AVAILABLE'
)
select
 (select max(committed_at) from hft.stock_command) cutoff_utc,
 (select count(*) from hft.stock_command) commands,
 (select count(*) from hft.stock_command_seal) seals,
 (select count(*) from hft.stock_entry) entries,
 (select count(*) from hft.stock_command c full join legs l on l.command_id=c.id
   where c.id is null or l.n is distinct from 2 or l.net is distinct from 0) ledger_errors,
 (select count(*) from hft.stock_command c full join hft.stock_command_seal s on s.command_id=c.id
   where c.id is null or s.command_id is null or s.quantity_micro is distinct from c.quantity_micro) seal_errors,
 (select count(*) from hft.stock_account a full join totals t on a.id=t.account_id
   where a.id is null or a.qty_micro<>coalesce(t.qty,0)) balance_errors,
 (select count(*) from hft.stock_account where account_kind='AVAILABLE' and
   (qty_micro<0 or reserved_micro<0 or reserved_micro>qty_micro)) reservation_errors,
 (select count(*) from accounts a full join registered r on a.serial_key=r.serial_no
   and a.item_code=r.item_code and a.warehouse_id=r.warehouse_id and a.legal_entity_id=r.legal_entity_id
   where a.id is null or r.serial_no is null or a.qty_micro<>1000000 or coalesce(a.batch_key,'')<>coalesce(r.batch_no,'')
   or a.product_version_code is distinct from r.product_version_code) serial_errors,
 (select count(*) from registered) serials_available,
 (select count(*) from hft.item where active) active_items,
 (select count(*) from hft_phase1_inventory.operation) operations,
 (select count(*) from hft_phase1_inventory.operation where action<>'OPENING' and payload::text ilike '%test%') review_markers,
 (select count(*) from hft.grn) grns,
 (select count(*) from hft_qr_media.label_event) label_events,
 (select count(*) from hft.planning_bom_activation) bom_activations;
