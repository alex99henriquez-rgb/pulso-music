# Flujos de GitHub Actions (pendientes de activar)

Estos archivos van en `.github/workflows/`. Se guardan aquí porque la sesión que publicó
el repositorio no tenía el permiso `workflow` de GitHub para crear flujos.

Para activarlos (una sola vez):

1. En una terminal con `gh`: `gh auth refresh -h github.com -s workflow`
2. `mkdir -p .github/workflows && git mv ci/release.yml ci/ios.yml .github/workflows/`
3. `git commit -m "ci: activar flujos" && git push`

`release.yml` compila el APK firmado al empujar una etiqueta `v*` y lo publica en Releases.
Necesita los secretos `ANDROID_KEYSTORE_BASE64`, `ANDROID_KEYSTORE_PASSWORD`,
`ANDROID_KEY_ALIAS` y `ANDROID_KEY_PASSWORD` (ya cargados en el repositorio).
