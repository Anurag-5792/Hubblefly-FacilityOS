import sharp from 'sharp';
import {createHash} from 'node:crypto';
import {assertHftEncodedImage} from '../masters/p3-item-gallery.ts';
/** Re-decode and re-encode into a bounded JPEG; no supplied MIME, dimensions,
 * EXIF or hash is trusted. The sanitized image is the persistent original.
 */
export async function sanitizeCapture(base64:unknown){
 if(typeof base64!=='string'||base64.length>1398104||! /^[A-Za-z0-9+/]+={0,2}$/.test(base64))throw Error('HF102_IMAGE_INPUT_INVALID');
 const input=Buffer.from(base64,'base64');if(input.length>1048576||input.toString('base64')!==base64)throw Error('HF102_IMAGE_INPUT_INVALID');
 const image=sharp(input,{limitInputPixels:16_777_216,failOn:'error'});const meta=await image.metadata();
 if(!['jpeg','png','webp'].includes(meta.format??'')||(meta.pages??1)!==1||!meta.width||!meta.height||meta.width<128||meta.height<128||meta.width>4096||meta.height>4096)throw Error('HF102_IMAGE_FORMAT_DENIED');
 const {data,info}=await image.rotate().resize({width:1600,height:1600,fit:'inside',withoutEnlargement:true}).flatten({background:'#ffffff'}).jpeg({quality:82}).toBuffer({resolveWithObject:true});
 if(data.length>1048576)throw Error('HF102_IMAGE_OUTPUT_TOO_LARGE');assertHftEncodedImage(data,'image/jpeg',info.width,info.height);
 return {imageBase64:data.toString('base64'),mimeType:'image/jpeg',width:info.width,height:info.height,sha256:createHash('sha256').update(data).digest('hex')};
}
