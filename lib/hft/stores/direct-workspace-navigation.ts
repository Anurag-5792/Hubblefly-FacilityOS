/** Exact presentation aliases. No API route or authorization is admitted here. */
export const directStoresViews={ '/stores':'balances','/stores/inventory':'history','/stores/receiving':'invoices','/stores/grn':'invoices','/stores/count':'count','/stores/issue':'issue' } as const;
export type DirectStoresView='balances'|'history'|'invoices'|'custody'|'count'|'issue'|'source';
export function directStoresAlias(path:string):DirectStoresView|null{
 return Object.prototype.hasOwnProperty.call(directStoresViews,path)?directStoresViews[path as keyof typeof directStoresViews]:null;
}
export function normalizeStoresView(value:string|null):DirectStoresView{
 return value==='history'||value==='invoices'||value==='custody'||value==='count'||value==='issue'||value==='source'?value:'balances';
}
export function storesTab(view:DirectStoresView):'BALANCES'|'HISTORY'|'INVOICES'|'CUSTODY'|'ISSUE'|'SOURCE'{
 return view==='source'?'SOURCE':view==='issue'?'ISSUE':view==='history'?'HISTORY':view==='invoices'?'INVOICES':view==='custody'?'CUSTODY':'BALANCES';
}
