import {createApi} from '../api.mjs';
export default {fetch: (request)=>createApi(process.env)(request)};
