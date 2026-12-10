# 読書管理アプリ — データベース設計

> この文書は [要件定義書（概要）](requirements.md) から分割した詳細ドキュメントです。
> データモデル（テーブル・カラム・enum）を定義します。実装は [schema.rb](../backend/db/schema.rb) に準拠します。
> ER 図は [基本設計（図）](basic-design.md) §3 を参照してください。

関連：[機能要件](functional-requirements.md) / [画面設計](screen-design.md) / [技術スタック](tech-stack.md)

---

> プロトタイプ（[`prototype/`](../prototype/)）で合意した種別（ジャンル・形態・タグ）・日付履歴・所要日数を反映したモデル。
> プロトタイプはインメモリのため、本番モデルでは「タグ＝多対多」「状態日付の履歴＝別テーブル」で表現する。

## 1. Book

| フィールド | 型 | 制約 | 説明 |
|---|---|---|---|
| `id` | bigint | PK, auto | 主キー |
| `user_id` | bigint | FK → users, NOT NULL | 所有者（§7） |
| `title` | string | NOT NULL | 書名（必須・255 文字以内） |
| `author` | string | NULL 可 | 著者名 |
| `status` | integer(enum) | NOT NULL, default: `want_to_read` | 状態（§2 enum） |
| `rating` | integer | NULL 可, 0〜5 | 評価（★）。0/未設定は評価なし |
| `memo` | text | NULL 可 | 感想メモ |
| `genre` | integer(enum) | NOT NULL, default: `other` | 主ジャンル（単一。§3 enum） |
| `media_type` | integer(enum) | NOT NULL, default: `book` | 形態（書籍/雑誌。§4 enum） |
| `position` | integer | NULL 可 | カラム内の並び順（ドラッグでの並び替えで保存。未設定は後ろ。読了カラムはキーで並ぶため使わない） |
| `isbn` | string | NULL 可 | ISBN（ハイフンなし。13 桁 / 10 桁）。書影の取得に使った ISBN |
| `cover_url` | string(500) | NULL 可 | 書影（表紙画像）の URL。**Google Books の画像（https・`books.google.com` / `books.googleusercontent.com`）だけ**保存できる |
| `created_at` | datetime | NOT NULL | 作成日時 |
| `updated_at` | datetime | NOT NULL | 更新日時 |

- タグは多対多（§5）、状態に入った日付の履歴は別テーブル（§6）で表現する。
- 所要日数（開始→読了）は §6 のイベントから**算出**し、保存しない。
- ISBN/JAN は `GET /api/books/lookup` で書誌（openBD）と表紙（Google Books）の照会に使う。書誌はタイトル・著者・形態の自動入力に使うだけで `books` には保存しないが、**ISBN と表紙の URL は `books` に保存する**（2026-09-30 追加。画像そのものは保存せず Google の画像を表示する）。照会の結果は、同じ ISBN で問い合わせ直さないよう `isbn_lookups`（§9）に取っておく。

---

## 2. status enum（Rails `enum`）

| 値（Vue/API） | 整数 | 表示（カラム名） |
|---|---|---|
| `want_to_read` | 0 | 読みたい |
| `reading` | 1 | 読書中 |
| `finished` | 2 | 読了 |

API のリクエスト/レスポンスでは文字列値（`want_to_read` など）でやり取りする（[機能要件](functional-requirements.md) §3 参照）。
enum に無い値は**検証エラー（422）**になる（`status` / `genre` / `media_type` とも `enum ..., validate: true`）。

---

## 3. genre enum（主ジャンル・単一）

| 値（Vue/API） | 整数 | 表示 |
|---|---|---|
| `classic_novel` | 0 | 古典・名作小説 |
| `liberal_arts` | 1 | 教養・人文・思想 |
| `health_body` | 2 | 健康・身体 |
| `practical` | 3 | 実用・暮らし |
| `other` | 4 | その他・未分類（既定） |
| `it_tech` | 5 | IT・技術（2026-09-27 追加。技術書・プログラミング） |

ジャンルの一覧は将来 UI で増減しうるが、当面はこの中分類を固定値とする。追加するときは既存の整数を変えずに末尾の番号を使う（整数で保存しているため、DB マイグレーションは不要）。画面の並び順は `frontend/src/types/book.ts` の `BOOK_GENRES`（IT・技術 は 実用・暮らし と その他・未分類 の間）。

---

## 4. media_type enum（形態・単一）

| 値（Vue/API） | 整数 | 表示 |
|---|---|---|
| `book` | 0 | 書籍（既定） |
| `magazine` | 1 | 雑誌 |

ISBN/JAN 登録時、`978`/`979` 始まりは `book`、`491` 始まり（定期刊行物）は `magazine` に自動判定する（[機能要件](functional-requirements.md) F6）。

---

## 5. Tag / BookTag（タグ・多対多）

タグは 1 冊に複数、複数の本で共有する。表記統一のため名称は一意にする。

`tags`

| フィールド | 型 | 制約 | 説明 |
|---|---|---|---|
| `id` | bigint | PK, auto | 主キー |
| `name` | string | NOT NULL, UNIQUE | タグ名（例: `名著` `宗教` `再読したい`） |
| `created_at` / `updated_at` | datetime | NOT NULL | 作成・更新日時 |

`book_tags`（中間テーブル）

| フィールド | 型 | 制約 | 説明 |
|---|---|---|---|
| `id` | bigint | PK, auto | 主キー |
| `book_id` | bigint | FK → books, NOT NULL | 書籍 |
| `tag_id` | bigint | FK → tags, NOT NULL | タグ |
| `created_at` / `updated_at` | datetime | NOT NULL | 作成・更新日時 |

- `(book_id, tag_id)` は UNIQUE（同じ本に同じタグを重複して付けない）。
- API では `tags: string[]`（名称配列）でやり取りし、サーバー側で**書き方をそろえて**（`Tag.normalize_name`：Unicode の NFKC 正規化＝全角英数字 → 半角・半角カナ → 全角・① → 1 など＋前後の空白を除く）重複をまとめ、`find_or_create` して紐づける。`Tag`・`HiddenTag` は Rails の `normalizes` で、保存するときも `find_by(name:)` で探すときも同じようにそろえる。フロントのタグ入力欄も同じく NFKC でそろえる。
- そろえたあとも DB が同じ名前とみなすもの（大文字・小文字、ひらがな・カタカナなど）は同じタグになるので、1 冊には 1 回だけ付ける（2 回付けると `(book_id, tag_id)` の UNIQUE に当たり保存に失敗していた。2026-10-04 に修正）。
- タグは全ユーザー共通の名称マスタ（`tags` に `user_id` は無い）。タグの選択肢は自分の本から集めるため、他人のタグ名は見えない。
- **共有なので `tags.name` を書き換えない**：画面からの名前の変更・まとめる・外す（タグの管理。`MyTags`）は、**自分の本の `book_tags` だけ**を付け替える・消す。名前を書き換えると、同じタグを付けているほかの人の本まで変わるため。誰の本にも付いていないタグは消す。
- **例外：書き方だけの変更**（it → IT、はな → ハナ など）：照合順序が同じ名前とみなすので付け替えでは変えられず、`tags.name` を書き換える（同じタグを付けているすべての本の表示が変わる）。そのため**管理者だけ**に許す（2026-10-04、ユーザーと相談して決定。`MyTags#change_spelling`）。
- 照合順序（`utf8mb4_0900_ai_ci`）は**大文字・小文字（Ruby / ruby）、ひらがな・カタカナ（はな / ハナ）、濁点・半濁点（ハ / パ）の違いを同じ名前とみなす**（2026-10-04 に開発 DB で確認）。`find_or_create` でもタグの管理でも、その違いだけの名前は同じタグになる。
- **タグ名の書き方をそろえる（データ移行）**：`20261004120000_normalize_tag_names` で、今ある `tags.name` と `hidden_tags.name` を NFKC でそろえた（例：`２０２６年` → `2026年`）。そろえた名前が別のタグと同じになる場合はそのタグにまとめる（DB が同じ名前とみなすものは UNIQUE で共存できないため、実際には名前の書き換えになる）。元に戻せない。
- **タグ名の統一（データ移行）**：`20260927120000_rename_tag_kenkouhou_to_kenkou` で `健康法` を `健康` にまとめた。`健康` が無ければ名前を書き換えるだけ、既にあれば `book_tags` を `健康` に付け替え（両方付いていた本は重複を消す）、`健康法` を削除する。付け替え後は元のタグを見分けられないため、元に戻せない（`down` は `IrreversibleMigration`）。

---

## 6. BookStatusEvent（状態に入った日の履歴）

カラム移動のたびに「その状態に入った日」を 1 レコード記録する。プロトタイプで合意した
「日付は上書きでなく履歴として追加」を表現する。

`book_status_events`

| フィールド | 型 | 制約 | 説明 |
|---|---|---|---|
| `id` | bigint | PK, auto | 主キー |
| `book_id` | bigint | FK → books, NOT NULL | 書籍 |
| `status` | integer(enum) | NOT NULL | 入った状態（§2 enum） |
| `occurred_on` | date | NOT NULL | 入った日（日付のみ。日本時間の日付） |
| `created_at` | datetime | NOT NULL | 記録日時 |

- **導出値**（API の `registered_on` / `started_on` / `finished_on`）：それぞれ最初の `want_to_read` / `reading` / `finished` の日。
- **所要日数**＝（最初の `finished` の `occurred_on`）−（最初の `reading` の `occurred_on`）。開始が無ければ非表示。
- 同一状態・同一日の重複は記録しない（`(book_id, status, occurred_on)` が UNIQUE）。
- **日付は日本時間**（`config.time_zone = "Tokyo"` の `Date.current`）。DB に保存する日時（`created_at` など）は UTC のまま。2026-10-02 より前に日本時間 0:00〜8:59 に記録した日付は前の日になっていたため、マイグレーション `FixStatusEventDatesToTokyo` で 1 日進めた（`created_at` の UTC の日付が `occurred_on` と同じで 15 時以降のもの）。

---

## 7. User / Session / Invitation（認証・招待制の登録）

セッション Cookie 方式で認証を行う（実装済み）。初期ユーザー（管理者）は seed で作成し、他のユーザーは**管理者が発行した招待コード**で登録する（公開サインアップは無し）。`books` は `user_id` で所有者に紐づく（1 対多）。

`users`

| フィールド | 型 | 制約 | 説明 |
|---|---|---|---|
| `id` | bigint | PK, auto | 主キー |
| `email` | string | NOT NULL, UNIQUE | ログイン ID（正規化：trim + 小文字化） |
| `password_digest` | string | NOT NULL | bcrypt ハッシュ（`has_secure_password`）。パスワードは 8 文字以上（変更時にモデルで検証） |
| `admin` | boolean | NOT NULL, 既定 false | 管理者（招待コード・パスワード再設定リンクを発行できる）。seed の初期ユーザーは true |
| `created_at` / `updated_at` | datetime | NOT NULL | 作成・更新日時 |

`sessions`

| フィールド | 型 | 制約 | 説明 |
|---|---|---|---|
| `id` | bigint | PK, auto | 主キー |
| `user_id` | bigint | FK → users, NOT NULL | 利用者 |
| `token` | string | NOT NULL, UNIQUE | セッショントークン（署名付き httpOnly Cookie `session_token` に保持） |
| `ip_address` | string | NULL 可 | 発行時の IP |
| `user_agent` | string | NULL 可 | 発行時の UA |
| `created_at` / `updated_at` | datetime | NOT NULL | 作成・更新日時 |

`invitations`

| フィールド | 型 | 制約 | 説明 |
|---|---|---|---|
| `id` | bigint | PK, auto | 主キー |
| `code` | string | NOT NULL, UNIQUE | 招待コード（base58・12 文字） |
| `inviter_id` | bigint | FK → users, NOT NULL | 発行した管理者 |
| `used_by_id` | bigint | FK → users, NULL 可 | 登録に使ったユーザー（ユーザー削除時は NULL に） |
| `used_at` | datetime | NULL 可 | 使用日時（NULL＝未使用） |
| `expires_at` | datetime | NOT NULL | 有効期限（発行から 7 日） |
| `created_at` / `updated_at` | datetime | NOT NULL | 作成・更新日時 |

- 招待は **1 回限り**。登録時は行ロックを取って使用済みにする。存在しない・使用済み・期限切れはどれも「招待コードが無効です」。

- ログイン時に `sessions` を 1 行作成し、その `token` を署名付き httpOnly Cookie に入れる。ログアウトで該当行を削除。
- 全 `/api/books*` は認証必須で `current_user` にスコープ。未認証は 401。
- **ユーザーを削除したとき**（アカウント削除）：`books`（とその `book_tags`・`book_status_events`）・`sessions`・`hidden_tags`・自分が発行した `invitations` を一緒に削除し、自分が使った招待の `used_by_id` は NULL にする。`tags` の名称マスタは残る。

---

## 8. HiddenTag（タグ候補から隠したタグ）

書籍フォームのタグ候補から、ユーザーが「×」で隠したタグ名。辞書の候補（`tags` に無い名前）も隠せるよう、`tags` への FK ではなく**名前**で持つ。本に付いているタグには影響しない。
- **本を削除したとき**：その本に付いていたタグが自分のほかの本に付いていなければ、そのタグ名の行も消す（候補に出なくなったタグが「隠した候補」に残り続けないように）。そのタグ名が辞書・定番タグにもある場合は、隠した記録が消えるので再び候補に出る。

`hidden_tags`

| フィールド | 型 | 制約 | 説明 |
|---|---|---|---|
| `id` | bigint | PK, auto | 主キー |
| `user_id` | bigint | FK → users, NOT NULL | 隠したユーザー（ユーザー削除で一緒に削除） |
| `name` | string | NOT NULL, 255 文字以内 | タグ名（本のタグと同じ書き方にそろえて保存：NFKC で全角英数字を半角などにし、前後の空白を除く。`Tag.normalize_name`） |
| `created_at` / `updated_at` | datetime | NOT NULL | |

- `(user_id, name)` は UNIQUE（同じタグを 2 回隠しても 1 件）。

## 9. IsbnLookup（ISBN で調べた結果のキャッシュ）

`GET /api/books/lookup` と表紙のまとめて取得で、ISBN で調べた結果（openBD の書誌・Google Books の表紙）を取っておき、同じ ISBN では外部に問い合わせない（2026-11-03 追加、#374）。Google Books の回数の上限（1 日 1,000 回・1 分 100 回）を無駄に使わないため。本番は使うときだけ起動するので、メモリではなく DB に置く。

- 書誌と表紙は、問い合わせる相手も失敗の仕方も違うので、**別々に**結果と調べた時刻を持つ
- **見つかった結果は 30 日、見つからなかった結果は 7 日**のあいだ使う（相手側にあとで登録されることがあるので、見つからないは短め）。過ぎたら、次に調べたときに問い合わせて上書きする（ISBN ごとに 1 行なので増え続けない）
- 上限に当たった・つながらなかった・鍵が無い、は取っておかない（次にまた問い合わせる）
- どのユーザーが調べたかは持たない（書誌・表紙は誰が調べても同じ）。ユーザーを削除しても残る

`isbn_lookups`

| フィールド | 型 | 制約 | 説明 |
|---|---|---|---|
| `id` | bigint | PK, auto | 主キー |
| `isbn` | string(13) | NOT NULL, UNIQUE | 正規化した ISBN（ハイフンなし） |
| `biblio_status` | string | NULL 可（`found` / `not_found`） | openBD の結果。まだ調べていなければ NULL |
| `title` / `author` | text | NULL 可 | openBD の書誌（`found` のとき） |
| `biblio_checked_at` | datetime | NULL 可 | openBD に問い合わせた時刻 |
| `cover_status` | string | NULL 可（`found` / `not_found`） | Google Books の結果 |
| `cover_url` | string(500) | NULL 可 | 表紙の URL（`found` のとき） |
| `cover_checked_at` | datetime | NULL 可 | Google Books に問い合わせた時刻 |
| `created_at` / `updated_at` | datetime | NOT NULL | |
