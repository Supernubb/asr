**Без релиза (обычная правка):**
`правишь код/док` -> `git status` -> `git add <файлы>` -> `git commit -m "fix/feat/docs: суть"` -> `git push origin main`

---

**С релизом (новая версия `X.Y.Z`):**

1. **Какую цифру менять:**
   `багфикс` -> `PATCH` (`1.0.1` -> `1.0.2`) | `новая фича` -> `MINOR` (`1.0.2` -> `1.1.0`) | `ломающее изменение` -> `MAJOR` (`1.1.0` -> `2.0.0`)
2. **`asr.bat`** -> обновить `VERSION = "X.Y.Z"` *(+ `README_TEXT`, если менялись флаги/меню)* -> сохранить **UTF-8 без BOM + CRLF**
3. **`CHANGELOG.md`** -> новый блок `## [X.Y.Z] - YYYY-MM-DD` под `## [Unreleased]` -> обновить compare-ссылки `[Unreleased]` и `[X.Y.Z]` внизу
4. **`README.md`** -> править только если менялись требования / флаги / меню / примеры
5. **`release.yml`, `.gitattributes`, `.gitignore`, `LICENSE`** -> не трогать *(если не менял саму сборку)*
6. **Заливка `main`** -> `git status` -> `git add asr.bat CHANGELOG.md README.md` -> `git commit -m "fix/feat: суть (vX.Y.Z)"` -> `git push origin main`
7. **Релиз** -> `git tag -a vX.Y.Z -m "Release vX.Y.Z"` -> `git push origin vX.Y.Z` *(не `--tags`!)*
8. **Проверка** -> **Actions** (✓) -> **Releases** (`vX.Y.Z Latest` + `asr.bat` + `.zip` + `SHA256SUMS.txt`) -> бейджи обновятся сами

---

**3 правила:**
`VERSION` == `CHANGELOG.md` == `vX.Y.Z` | сначала `push main` -> потом `tag` -> потом `push vX.Y.Z` | опубликованный тег не двигать -> сразу новый `PATCH`