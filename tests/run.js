const {lua,lauxlib,lualib,to_luastring}=require('fengari');const L=lauxlib.luaL_newstate();lualib.luaL_openlibs(L);
if(lauxlib.luaL_dofile(L,to_luastring(process.argv[2]))!==0){console.log('ERREUR:',lua.lua_tojsstring(L,-1));process.exit(1)}
