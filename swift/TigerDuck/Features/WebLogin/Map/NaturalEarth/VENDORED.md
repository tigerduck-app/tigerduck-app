# Vendored copy

`world.tdmap`, `east_asia.tdmap` and `taiwan.tdmap` are the outlines the TigerDuck Web sign-in
page's map draws, copied byte for byte from the Android app
([tigerduck-app/tigerduck-app-android](https://github.com/tigerduck-app/tigerduck-app-android))
at commit `226913bd78198af006c70c06ce4df3d37bea25c7` (pull request #798), where they are
`app/src/main/assets/maps/`; they last changed there in `bd6b0e3ea5bcadbb67edf461b3e5edc71d0ee3bc`.

That repository's `tools/maps/build_web_login_maps.py` builds them from Natural Earth's vector data
release v5.1.2 (public domain, see `LICENSE`), checking each source file against its pinned
SHA-256, and describes the `TDM1` format `WebLoginMapData` reads.

- `world.tdmap` SHA-256: `41bf0acbee90d994140014b6e0b70eb3f0f1edce640b3b5cc9367568821b02fa`
- `east_asia.tdmap` SHA-256: `9fccc57fcd109f0450b1befbd0cdea6c1dbe36c3bef082ed59575b8e80f2a4d2`
- `taiwan.tdmap` SHA-256: `b22ab041d1bf1fdfe4e0eac6f02ced2ebc991546b9e506d790940256b8fe2384`

To update, copy the three files from a newer Android commit, change the commit and the checksums
here, and keep `WebLoginMapArea` in step with that commit's `WebLoginMapArea.kt`.
