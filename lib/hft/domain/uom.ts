/** Literal canonical UOM: case-sensitive, no trim, normalization or conversion.
 * Preserve the existing ASCII token shape except for permitting lowercase.
 * Matching a stored item is a separate protected database check.
 */
export function validLiteralUom(value:unknown):value is string{
 return typeof value==='string'&&/^[A-Za-z0-9][A-Za-z0-9._-]{1,63}$/.test(value);
}
export function literalUom(value:unknown,code:string):string{
 if(!validLiteralUom(value))throw Error(code);
 return value;
}
