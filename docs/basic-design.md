# 読書管理アプリ — 基本設計（画面遷移・ER・データフロー）

[要件定義書（概要）](requirements.md) と各詳細ドキュメントを土台に、実装に向けた **How** を図で整理する。
図は GitHub 上で描画される [Mermaid](https://mermaid.js.org/) 記法で記述している。

対応関係：[機能要件](functional-requirements.md)（ユースフロー・API）・[画面設計](screen-design.md)（画面仕様）・
[データベース設計](database-design.md)（データモデル）を、本書で「遷移／構造／流れ」の観点から図示する。

---

## 1. システム構成

フロント（Vue SPA）は Vite の開発プロキシ経由で Rails API を呼び、Rails は ActiveRecord で MySQL にアクセスする。
ポートは固定（[CLAUDE.md](../CLAUDE.md) §8）。

```mermaid
flowchart LR
    Browser["ブラウザ<br/>Vue 3 SPA"] -->|"/api/* リクエスト"| Proxy["Vite Dev Server<br/>:5173"]
    Proxy -->|"REST / JSON"| API["Rails API<br/>:3000"]
    API -->|"ActiveRecord"| DB[("MySQL<br/>:3306")]
    API -.->|"JSON レスポンス"| Proxy
    Proxy -.-> Browser
```

- フロントは `/api/*` を叩くだけで、プロキシが `http://localhost:3000` に転送する（CORS/ポート差異を吸収）。
- 本番（AWS、[インフラ設計](infrastructure.md)）では EC2 上の **nginx** が同じ役割を担う（SPA を配信し、`/api` と `/up` を Rails コンテナへ転送）。HTTPS は CloudFront で終端する。

---

## 2. 画面遷移図

画面は [画面設計](screen-design.md) の S1〜S9。未ログインならログイン画面（S5）、ログイン後はボード（S1）を中心に、各機能はモーダルで開いて閉じると戻る。

```mermaid
flowchart TD
    S5L["S5 ログイン<br/>（/login）"]
    S5R["S5 新規登録<br/>（/register?invite=コード）"]
    S5P["S5 パスワード再設定<br/>（/reset?token=トークン）"]
    S1["S1 カンバンボード<br/>（/ ・メイン画面）"]
    S8["S8 読了一覧<br/>（/finished）"]
    S9["S9 統計<br/>（/stats）"]
    S3["S3 追加フォーム<br/>（モーダル）"]
    S4["S4 編集フォーム<br/>（モーダル）"]
    S6["S6 管理<br/>（モーダル・管理者のみ）"]
    S7["S7 アカウント<br/>（モーダル）"]

    S5L -->|"ログイン"| S1
    S5L <-->|"新規登録 / ログインへ"| S5R
    S5R -->|"登録"| S1
    S5P -->|"設定"| S1
    S1 -->|"ログアウト / 401"| S5L
    S1 -->|"＋ 本を追加"| S3
    S3 -->|"保存 / キャンセル"| S1
    S1 -->|"カードをクリック"| S4
    S4 -->|"更新 / 削除 / キャンセル"| S1
    S1 -->|"管理"| S6
    S1 -->|"アカウント"| S7
    S7 -->|"アカウント削除"| S5L
    S1 -->|"カードをドラッグ<br/>（status 更新・並び替え。画面は留まる）"| S1
    S1 <-->|"ヘッダの 読了一覧 / ボード"| S8
    S8 -->|"行をクリック"| S4
    S1 <-->|"ヘッダの 統計 / ボード"| S9
    S8 <-->|"ヘッダの 統計 / 読了一覧"| S9
```

- 画面の切り替えは **vue-router**（`frontend/src/router/index.ts`）。URL ごとに画面を持つので、ブラウザの「戻る」・再読み込み・ブックマークが効く。S3・S4・S6・S7 はモーダルの開閉（URL は変わらない）。

  | URL | 画面 | 条件（ナビゲーションガード） |
  |---|---|---|
  | `/` | S1 ボード | ログイン必須（未ログインなら `/login` へ） |
  | `/finished` | S8 読了一覧 | ログイン必須。S1 と同じ部品（`KanbanBoard.vue`）に `view: 'finished'` を渡す |
  | `/stats` | S9 統計 | ログイン必須。S1 と同じ部品に `view: 'stats'` を渡す |
  | `/login` | S5 ログイン | ログイン済みなら `/` へ |
  | `/register?invite=<コード>` | S5 新規登録（コード入力済み） | ログイン済みなら `/` へ |
  | `/reset?token=<トークン>` | S5 パスワード再設定 | ログイン状態に関係なく表示 |
  | それ以外 | `/` へ転送 | |

- 以前のリンク形式 `/?invite=<コード>` ・ `/?reset=<トークン>` も使えるよう、ガードで新しい URL へ転送する。
- ログイン中のユーザーは `frontend/src/lib/auth.ts` で共有する（最初の 1 回だけ `GET /api/session` で確認）。`App.vue` は `RouterView` で画面を出し、各画面の「ログインした」「ログイン画面へ」などの知らせを受けて URL を移す。
- 本番（nginx）は `try_files $uri $uri/ /index.html` なので `/login` などを直接開いてもアプリが返る。
- カード移動はページ遷移せず、その場で状態更新して再描画する。

---

## 3. ER 図

`books` を中心に、タグ（多対多）と状態イベント（日付履歴）を持つ（[データベース設計](database-design.md) に準拠）。

```mermaid
erDiagram
    books ||--o{ book_tags : "has"
    tags ||--o{ book_tags : "has"
    books ||--o{ book_status_events : "logs"
    books {
        bigint id PK "主キー"
        bigint user_id FK "NOT NULL, 所有者"
        string title "NOT NULL, 書名"
        string author "NULL可, 著者"
        int status "NOT NULL default 0, enum(0:読みたい/1:読書中/2:読了)"
        int rating "NULL可, 0-5, 評価"
        text memo "NULL可, 感想"
        int genre "NOT NULL default 4(その他), enum(0-5 主ジャンル)"
        int media_type "NOT NULL default 0, enum(0:書籍/1:雑誌)"
        int position "NULL可, カラム内並び順"
        string isbn "NULL可, ISBN（書影の取得に使った）"
        string cover_url "NULL可, 書影の URL（Google の画像だけ）"
        datetime created_at "NOT NULL"
        datetime updated_at "NOT NULL"
    }
    tags {
        bigint id PK
        string name "NOT NULL UNIQUE, タグ名"
    }
    book_tags {
        bigint id PK
        bigint book_id FK "books"
        bigint tag_id FK "tags"
    }
    book_status_events {
        bigint id PK
        bigint book_id FK "books"
        int status "NOT NULL, 入った状態"
        date occurred_on "NOT NULL, 入った日"
        datetime created_at "NOT NULL"
    }
```

- 所要日数（開始→読了）は `book_status_events` から算出し、保存しない。ISBN と書影（表紙画像）の URL は保存する（書影を付け直せるように。画像そのものは保存せず Google の画像を表示）。書誌（タイトル・著者）は照会で入力を補うだけ（本には保存しない）。照会の結果は `isbn_lookups` に取っておき、同じ ISBN では外部に問い合わせない（[データベース設計](database-design.md) §9）。
- `books` は `user_id` で所有者（`users`）に紐づく（認証は実装済み。§3.1）。

### 3.1 認証（招待制の複数ユーザー・実装済み）

認証を**セッション Cookie 方式**で実装済み。`users` / `sessions` / `invitations`（[データベース設計](database-design.md) §7）を持ち、`books` は `user_id` で所有者に 1 対多で紐づく。公開サインアップは無く、初期ユーザー（管理者）は seed で作成し、他のユーザーは管理者が発行した招待コードで登録する（[複数ユーザー対応](multi-user.md)）。

```mermaid
erDiagram
    users ||--o{ books : "owns"
    users ||--o{ sessions : "has"
    users ||--o{ invitations : "issues"
    users ||--o{ hidden_tags : "hides"
    users {
        bigint id PK
        string email "ログイン ID"
        string password_digest "bcrypt"
        boolean admin "招待を発行できる"
    }
    invitations {
        bigint id PK
        string code "1 回限り"
        bigint inviter_id FK
        bigint used_by_id FK
        datetime expires_at "7 日"
    }
    hidden_tags {
        bigint id PK
        bigint user_id FK
        string name "候補から隠したタグ名"
    }
    sessions {
        bigint id PK
        bigint user_id FK
        string token "署名付き httpOnly Cookie"
    }
    books {
        bigint id PK
        bigint user_id FK "所有者"
        string title
    }
    isbn_lookups {
        string isbn "UNIQUE。ユーザーとは結ばない"
        string biblio_status "openBD の結果"
        string cover_status "Google Books の結果"
    }
```

- ログインで `sessions` を作成し `token` を署名付き httpOnly Cookie（`session_token`, SameSite=Lax。本番は secure）に保持。フロントは同一オリジン（開発は Vite プロキシ、本番は nginx）なので Cookie が自動送受信される。
- 全 `/api/books*` は認証必須で `current_user` にスコープ。**未認証は 401**（フロントはログイン画面へ）。

---

## 4. データフロー

### 4.1 一覧表示（画面初期化）

```mermaid
sequenceDiagram
    participant U as 利用者
    participant V as Vue SPA
    participant R as Rails API
    participant D as MySQL
    U->>V: ボードを開く
    V->>R: GET /api/books?status=<各カラム>&offset=0&per_page=20（3 カラム並行）
    R->>D: SELECT ... ORDER BY ... LIMIT/OFFSET（+ COUNT で total）
    D-->>R: 該当範囲の書籍 + 総件数
    R-->>V: 200 { items:[...], pagination:{ page, per_page, total, total_pages } }
    V-->>U: 各カラムに 20 件＋「もっと見る（残り N 件）」
    U->>V: もっと見る
    V->>R: GET /api/books?status=...&offset=<読み込み済み件数>&per_page=20
```

- 一覧はページング対応（`page` 既定1・下限1、`per_page` 既定100・1〜200 にクランプ）。`offset`（0 以上）を指定すると `page` より優先。レスポンスは `{ items, pagination }` エンベロープ。
- 並びは既定 `position IS NULL, position, created_at, id`。`sort`（`finished_on` / `registered_on` / `rating` / `duration_days`）＋`dir`（`asc`/`desc`）で並び替え（値が無い本は末尾、同値はタイトル順。position は使わない）。不正な `sort` は無視。
- カンバンは**カラム（status）ごとに個別取得**し、初期 20 件・「もっと見る」で追加読込（`useKanbanColumns`）。件数表示は `total`。読了一覧（S8）は読了カラムと同じデータを使い、50 件まで・「もっと見る」で 50 件ずつ読み込む（`loadMore(status, FINISHED_LIST_PAGE_SIZE)`）。
  - 追加読込は **`offset` = 読み込み済み件数**。D&D でカードが移るとページ境界がずれるため、page 番号ではなく offset で取りこぼしを防ぐ（重複は id で除外）。
  - 読了カラムの並び替えはページをまたいで正しくなるよう**サーバー側**（`sort`/`dir`）で行い、変更時は先頭から取り直す。
  - 読了カラムはキーで並べるため**カラム内の手動並び替えの対象外**。他カラムからドロップしたときは status だけ更新し、読了カラムを取り直してキー順の位置に置く（reorder は呼ばない）。
  - 絞り込み変更時は各カラムを先頭 20 件に戻す。追加・編集・削除後は読み込み済み件数を保って取り直す（上限 200）。
- タグ選択肢の収集のみ全ページを集約する（`listAllBooks`）。

### 4.2 カード移動＝ステータス変更（カンバンの中心操作）

```mermaid
sequenceDiagram
    participant U as 利用者
    participant V as Vue SPA
    participant R as Rails API
    participant D as MySQL
    U->>V: カードを「読書中」へドラッグ
    V-->>U: 落とした位置へカードを先に動かす（楽観的更新）
    V->>R: PATCH /api/books/1 { status: "reading" }
    R->>D: UPDATE books SET status=1 WHERE id=1
    R->>D: INSERT book_status_events (book_id=1, status=1, occurred_on=today)
    D-->>R: OK
    R-->>V: 200 { id:1, status:"reading", started_on:"2026-07-10", ... }
    V->>R: PATCH /api/books/reorder { ids: [...] }（読みたい・読書中へ落としたとき）
    R-->>V: 204（カラム内の並び順を保存）
    Note over V,R: 読了へ落としたときは reorder を呼ばず、読了カラムを取り直してキー順の位置に置く
    Note over V,R: 失敗時はエラーメッセージと「再読み込み」を出し、サーバーから取り直して元に戻す
    Note over R,D: 状態に入った日を履歴として記録（同一状態・同一日は重複記録しない）
```

### 4.3 登録 / 編集 / 削除

| 操作 | 画面 | API | DB |
|---|---|---|---|
| 登録 | S3 追加フォーム | POST /api/books（種別・タグ含む） | INSERT（+ book_tags / status_event） |
| 編集（評価・メモ・種別・タグ含む） | S4 編集フォーム | PATCH /api/books/:id | UPDATE（+ book_tags 同期） |
| 削除 | S4 編集フォーム | DELETE /api/books/:id | DELETE |
| 一覧絞り込み | S1 ヘッダ | GET /api/books?status=&genre=&q=&author=&tag=&rating=&sort=&dir=&page=\|offset=&per_page= | SELECT（AND 条件・ORDER BY・LIMIT/OFFSET） |
| 読了冊数 | S8 見出し・S9 統計 | GET /api/books/stats | status=finished の本の数（COUNT）と、本ごとの最初の読了日（`GROUP BY book_id` の `MIN(occurred_on)`）。選べる年・今年・今月・選んだ年（`?year=`）の冊数と月ごとはその日付を Ruby で数え、ジャンル別は選んだ年の本の `GROUP BY genre`、よく読んだ著者は `GROUP BY author`（上位 5 人）で数える。前の年（選んだ年の 1 つ前）の冊数と月ごとも同じ日付から数える（4 クエリ） |
| CSV 書き出し | S7 CSV | GET /api/books/export | 自分の本を tags・status_events と一緒に SELECT（登録順）し、`BookCsvExporter` で BOM 付き CSV にして `send_data` |
| CSV 読み込み | S7 CSV | POST /api/books/import { csv, dry_run } | `BookCsvImporter` が行を検査（エラーがあれば何も INSERT せず 422）→ 自分の本の ISBN・タイトル＋著者と照らして重複を飛ばす（タイトル＋著者は `WEIGHT_STRING` で DB の照合順序と同じ比べ方）→ 本番は 1 トランザクションで books・tags（無い名前だけ。DB が同じとみなす名前は 1 つに）・book_tags・book_status_events（CSV の日付。今の状態の日付が無ければ今日）を、それぞれ `insert_all` でまとめて INSERT（1 冊ずつ作ると 1 冊に約 8 回問い合わせ、1,000 冊で 23 秒かかったため。まとめると 0.3 秒。#305） |
| タグの管理 | S7 タグ | GET /api/tags、PATCH /api/tags/rename { from, to }、DELETE /api/tags/remove?name= | `MyTags`：自分の本の book_tags だけを付け替える（UPDATE tag_id。両方付いた本は DELETE）・外す（DELETE）。`tags` の名前は書き換えない（全ユーザーで共有のため）。誰も使わなくなった tags と、自分の本で使われなくなった hidden_tags を DELETE |
| 表紙のまとめて取得 | S7 表紙 | GET /api/books/missing_covers、POST /api/books/fetch_covers { after_id } | `BookCoverFetcher`：ISBN があって cover_url が空の自分の本を id 順に 10 冊 SELECT → 1 冊ずつ、`isbn_lookups` に取っておいた表紙の結果があればそれを使い、無ければ間を 0.6 秒空けて Google Books に問い合わせて結果を保存（`IsbnLookup` → `GoogleBooksClient.lookup`：`isbn:` で無ければ題名＋著者で探して ISBN が一致する本だけ。1 分 100 回の上限を超えないため）→ 見つかれば books UPDATE（cover_url）。上限（429・403。本文の「per day」で 1 日か 1 分かを見分ける）・鍵なし・失敗なら止める。画面が last_id を after_id にして繰り返す（1 回のリクエストを短くするため） |
| カラム内並び替え | S1 カラム（D&D） | PATCH /api/books/reorder { ids:[...] } | UPDATE position（渡した id を 0..n-1、同じ status の残りは既存順で n.. に詰める・1 クエリ） |
| ログイン | ログイン画面 | POST /api/session { email, password } | sessions INSERT ＋ 署名付き httpOnly Cookie 発行（IP ごとに 3 分 10 回まで、超過は 429） |
| ログアウト | ヘッダ | DELETE /api/session | sessions DELETE ＋ Cookie 削除 |
| ログイン状態確認 | 画面初期化 | GET /api/session | 現在の current_user（`id` / `email` / `admin`）を返す（未認証 401） |
| 招待コードで登録 | 登録画面 | POST /api/registration { invitation_code, email, password, password_confirmation } | users INSERT ＋ invitations UPDATE（行ロック・使用済みに）＋ sessions INSERT。コード不正・メール重複・パスワード不備は 422 |
| ユーザー一覧 | 管理 → ユーザータブ（管理者のみ） | GET /api/users | users SELECT（`id` / `email` / `admin` / `created_at`）。一般ユーザーは 403 |
| 再設定リンクの発行 | 管理 → ユーザータブ（管理者のみ） | POST /api/users/:user_id/password_reset_link | 署名付きトークン（`has_secure_password` の reset token・24 時間・DB 非保存）を返す |
| 再設定リンクの確認 | 再設定画面を開いた時 | GET /api/password_reset?token= | 使えれば `{ email }`、無効・期限切れ・使用済みは 422（フォームを出さない）。3 分 30 回まで |
| パスワード再設定 | 再設定画面（`/reset?token=TOKEN`） | PATCH /api/password_reset { token, password, password_confirmation } | users UPDATE ＋ そのユーザーの sessions 全 DELETE ＋ sessions INSERT（この端末でログイン）。無効・期限切れ・使用済みは 422。3 分 10 回まで |
| タグ候補を隠す / 戻す | S3・S4 のタグ候補（× / 「隠した候補」） | GET / POST /api/hidden_tags、DELETE /api/hidden_tags/:id | hidden_tags SELECT / INSERT / DELETE（ユーザーごと。本のタグは変えない） |
| アカウント削除 | ヘッダ「アカウント」→ アカウント削除タブ | DELETE /api/registration { current_password } | users DELETE（books・sessions・hidden_tags・発行した invitations も削除、使った invitations の used_by_id は NULL）＋ Cookie 削除。パスワード違い・最後の管理者は 422。3 分 10 回まで |
| 招待の一覧 / 発行 / 削除 | 管理 → 招待タブ（管理者のみ） | GET / POST /api/invitations、DELETE /api/invitations/:id | invitations SELECT / INSERT / DELETE（未使用のみ）。一般ユーザーは 403 |
| パスワード変更 | ヘッダ「アカウント」→ パスワード変更タブ | PATCH /api/password { current_password, password, password_confirmation } | users UPDATE（8 文字以上）＋ 自分以外の sessions DELETE（他端末は失効・操作中は維持）。不備は 422 |

### 4.4 ISBN/バーコードから登録

```mermaid
sequenceDiagram
    participant U as 利用者
    participant V as Vue SPA
    participant R as Rails API
    participant O as 書誌API(openBD)
    participant G as 書影API(Google Books)
    U->>V: ISBN入力 or バーコード読取
    V->>R: GET /api/books/lookup?isbn=<code>
    Note over R: isbn_lookups に取っておいた結果があれば、書誌・表紙それぞれ問い合わせずに使う<br/>（見つかった結果は 30 日・見つからなかった結果は 7 日）
    R->>O: GET /v1/get?isbn=<code>（取っておいた結果が無いときだけ。接続 3 秒・読み取り 5 秒で打ち切り）
    O-->>R: 書誌(タイトル/著者) or null
    R->>G: GET /books/v1/volumes?q=isbn:<code>&key=…（取っておいた結果が無いときだけ。鍵が無ければ呼ばない。3 秒 / 5 秒で打ち切り）
    G-->>R: 表紙画像の URL or なし
    Note over R: 見つかった・見つからなかった結果を isbn_lookups に保存（上限・失敗・鍵なしは保存しない）
    R-->>V: 200 { isbn, found, title, author, media_type, cover_url }（不正な ISBN は 422）
    alt 取得成功（found: true）
        V-->>U: タイトル・著者を自動補完 / 形態を自動セット / 表紙があれば表紙欄に表示（保存時に isbn・cover_url も保存）
    else 雑誌(491)・該当なし・失敗
        V-->>U: 手入力にフォールバック（形態は判定結果をセット）
    end
```

---

## 5. 画面の構成要素と対応 API

各画面（[画面設計](screen-design.md)）が使う API・データの対応。

| 画面/要素 | 主な構成要素 | 使う API | 備考 |
|---|---|---|---|
| S1 カンバンボード | 3 カラム（件数付き見出し）、カードリスト、追加ボタン、絞り込み（キーワード/ジャンル/タグ/評価）、読了の並び替え、カラム内 D&D 並び替え（キーボードは Option ＋ 矢印キー） | GET /api/books?status=&genre=&q=&tag=&rating=&sort=&dir=&offset=&per_page=、PATCH /api/books/reorder | 絞り込みは AND。カラムごとにページング（20 件＋もっと見る）。読了のキー並び替えはサーバー側、カラム内の手動順は position に保存 |
| S2 書籍カード | 書影（あれば左に 60×86）、ジャンル/雑誌バッジ、タイトル・著者・★・タグ・日付・所要日数、ドラッグ操作（キーボードは Option ＋ 矢印キー） | PATCH /api/books/:id | ドラッグで status 更新＋状態イベント記録。カラム内ドロップは position 更新 |
| S3 追加フォーム | ISBN/バーコード登録（書誌＋表紙）、タイトル(必須)・著者・ステータス・ジャンル・形態・評価・メモ・タグ・タグ提案、保存/キャンセル | GET /api/books/lookup、POST /api/books | 成功で該当カラムに追加 |
| S4 編集フォーム | 表紙欄（ISBN で表紙だけ取得・外す）、全項目入力（種別・タグ含む）、更新/削除/キャンセル | GET /api/books/lookup（表紙欄）、PATCH・DELETE /api/books/:id | 削除は確認の上 |
| S5 ログイン / 新規登録 / 再設定 | 各フォーム | /api/session、/api/registration、/api/password_reset | §4.3 |
| S6 管理 | 招待タブ・ユーザータブ | /api/invitations、/api/users、/api/users/:id/password_reset_link | 管理者のみ |
| S7 アカウント | パスワード変更・CSV（書き出し・読み込み）・タグ・表紙・アカウント削除タブ | /api/password、GET /api/books/export、POST /api/books/import、GET /api/tags、PATCH /api/tags/rename、DELETE /api/tags/remove、GET /api/books/missing_covers、POST /api/books/fetch_covers、DELETE /api/registration | 書き出しは CSV ファイルの保存（リンクの `download`）。読み込みはファイルをブラウザで文字にして JSON で送る（dry_run で確認 → 本番） |
| S8 読了一覧 | 読了（件数）・今年 / 今月の読了冊数・並び替え・列の見出し付きの 2 段の行一覧・もっと見る | GET /api/books?status=finished&genre=&q=&tag=&rating=&sort=&dir=&offset=&per_page=、GET /api/books/stats | S1 の読了カラムと同じデータを使う（開いたときに 50 件まで追加で読み込む） |
| S9 統計 | 今年・今月・これまでの読了冊数、表示する年、月ごとの棒グラフ（前の年と並べて比べる）、ジャンル別・よく読んだ著者の横棒 | GET /api/books/stats?year= | 絞り込みには連動しない。年を選ぶと取り直す |

---

## 6. フロントの状態管理方針（概要）

- ボードの書籍は composable `useKanbanColumns`（`frontend/src/composables/`）がカラム（status）ごとに保持する（§4.1）。絞り込みの条件とタグの選択肢は `useBoardFilters`、読了冊数の統計は `useBookStats`、カードの移動（ドラッグとキーボード）は `useCardMove` が持つ（どれも `KanbanBoard.vue` から使う。#371）。状態管理ライブラリ（Pinia 等）は使わない。
- カード移動は**楽観的更新**（先に画面を動かし、API 失敗時はサーバーから取り直して元に戻す）。登録・編集・削除の後は読み込み済み件数を保って取り直す。
- ログイン中のユーザーは `frontend/src/lib/auth.ts` の `currentUser` で画面をまたいで共有し（§2）、`App.vue` が props でボードへ渡す。API が 401 を返したらログイン画面へ戻す。
- タグの選択肢・よく使うタグ（全ページを集約。`useBoardFilters`）と、タグ候補から隠したタグ（`GET /api/hidden_tags`）は `KanbanBoard.vue` が持ち、書籍フォームへ渡す。
- API クライアントは `frontend/src/api/`（`http.ts` の `request` を基点に、books / hiddenTags / session / registration / invitations / users / password / passwordReset）。エラーは `{ errors: [...] }` を `ApiError` に変換する。
