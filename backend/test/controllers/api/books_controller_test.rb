require "test_helper"

module Api
  class BooksControllerTest < ActionDispatch::IntegrationTest
    setup do
      @owner = users(:owner)
      @book = books(:readable_code) # owner の本（status: reading, author: Dustin Boswell）
      # 以降のリクエストは owner でログイン済み（Cookie がテスト内で維持される）
      post api_session_url, params: { email: @owner.email, password: "password" }
    end

    test "index は items とページ情報を返す" do
      get api_books_url
      assert_response :success
      body = JSON.parse(response.body)
      assert_equal Book.count, body["items"].size
      assert body["items"].first.key?("status")
      assert_equal Book.count, body["pagination"]["total"]
      assert_equal 1, body["pagination"]["page"]
    end

    test "index は status で絞り込める" do
      get api_books_url, params: { status: "reading" }
      assert_response :success
      items = JSON.parse(response.body)["items"]
      assert items.all? { |b| b["status"] == "reading" }
      assert_includes items.map { |b| b["id"] }, @book.id
    end

    test "index は不正な status を無視して全件返す" do
      get api_books_url, params: { status: "unknown" }
      assert_response :success
      assert_equal Book.count, JSON.parse(response.body)["items"].size
    end

    test "index は author の部分一致で絞り込める" do
      get api_books_url, params: { author: "Boswell" }
      assert_response :success
      items = JSON.parse(response.body)["items"]
      assert_equal [ @book.id ], items.map { |b| b["id"] }
    end

    test "index は q でタイトルまたは著者の部分一致で絞り込める" do
      get api_books_url, params: { q: "リーダブル" } # タイトルに一致
      assert_equal [ @book.id ], JSON.parse(response.body)["items"].map { |b| b["id"] }

      get api_books_url, params: { q: "Boswell" } # 著者に一致
      assert_equal [ @book.id ], JSON.parse(response.body)["items"].map { |b| b["id"] }
    end

    test "index の q はメモの部分一致でも絞り込める（全角・半角の違いは同じとみなす）" do
      hit = @owner.books.create!(title: "設計の本", memo: "第3章のDDDが良かった")
      miss = @owner.books.create!(title: "別の本", memo: "第4章が良かった")
      ids_for = ->(q) do
        get api_books_url, params: { q: q }
        JSON.parse(response.body)["items"].map { |b| b["id"] }
      end

      assert_equal [ hit.id ], ids_for.("第3章")
      assert_equal [ hit.id ], ids_for.("ｄｄｄ") # 全角・小文字でも当たる
      assert_not_includes ids_for.("第3章"), miss.id
    end

    test "index の q と author は % や _ を文字として扱う（何にでも一致しない）" do
      hit = @owner.books.create!(title: "100%の本", author: "a_b")
      get api_books_url, params: { q: "%" }
      assert_equal [ hit.id ], JSON.parse(response.body)["items"].map { |b| b["id"] }

      get api_books_url, params: { author: "_" }
      assert_equal [ hit.id ], JSON.parse(response.body)["items"].map { |b| b["id"] }
    end

    test "index は rating で絞り込める（1〜5 はその★以上、unrated は未評価、ほかの値は絞り込まない）" do
      five = @owner.books.create!(title: "★5", rating: 5)
      four = @owner.books.create!(title: "★4", rating: 4)
      three = @owner.books.create!(title: "★3", rating: 3)
      zero = @owner.books.create!(title: "★0", rating: 0)
      ids_for = ->(rating) do
        get api_books_url, params: { rating: rating }
        assert_response :success
        JSON.parse(response.body)["items"].map { |b| b["id"] }
      end

      four_or_more = ids_for.("4")
      assert_includes four_or_more, five.id
      assert_includes four_or_more, four.id
      assert_includes four_or_more, @book.id # fixture は ★4
      assert_not_includes four_or_more, three.id
      assert_not_includes four_or_more, zero.id
      assert_equal [ five.id ], ids_for.("5")
      unrated = ids_for.("unrated")
      assert_includes unrated, zero.id
      assert_includes unrated, books(:want_to_read_sample).id # fixture は未評価（nil）
      assert_not_includes unrated, three.id
      assert_not_includes unrated, @book.id
      assert_includes ids_for.("9"), three.id # 範囲外は無視
      assert_includes ids_for.("abc"), three.id
    end

    test "index は genre で絞り込める" do
      target = @owner.books.create!(title: "教養本", genre: :liberal_arts)
      get api_books_url, params: { genre: "liberal_arts" }
      assert_response :success
      ids = JSON.parse(response.body)["items"].map { |b| b["id"] }
      assert_includes ids, target.id
      assert_not_includes ids, @book.id # fixture は既定 other
    end

    test "it_tech（IT・技術）で作成・絞り込みできる" do
      post api_books_url, params: { book: { title: "リーダブルコード", genre: "it_tech" } }
      assert_response :created
      created = JSON.parse(response.body)
      assert_equal "it_tech", created["genre"]

      get api_books_url, params: { genre: "it_tech" }
      assert_equal [ created["id"] ], JSON.parse(response.body)["items"].map { |b| b["id"] }
    end

    test "index は不正な genre を無視して全件返す" do
      get api_books_url, params: { genre: "sci_fi" }
      assert_response :success
      assert_equal Book.count, JSON.parse(response.body)["items"].size
    end

    test "index は tag（名称）で絞り込める" do
      tagged = @owner.books.create!(title: "名著本", tag_names: [ "名著" ])
      get api_books_url, params: { tag: "名著" }
      assert_response :success
      ids = JSON.parse(response.body)["items"].map { |b| b["id"] }
      assert_equal [ tagged.id ], ids
    end

    test "index は複数条件を AND で併用できる" do
      hit = @owner.books.create!(title: "hit", status: :reading, genre: :liberal_arts, author: "Ada")
      @owner.books.create!(title: "miss", status: :finished, genre: :liberal_arts, author: "Ada")
      get api_books_url, params: { status: "reading", genre: "liberal_arts", author: "Ada" }
      assert_response :success
      assert_equal [ hit.id ], JSON.parse(response.body)["items"].map { |b| b["id"] }
    end

    test "index は per_page と page で分割し total を返す" do
      Book.delete_all
      5.times { |i| @owner.books.create!(title: "本#{i}") }
      get api_books_url, params: { per_page: 2, page: 1 }
      body = JSON.parse(response.body)
      assert_equal 2, body["items"].size
      assert_equal 5, body["pagination"]["total"]
      assert_equal 3, body["pagination"]["total_pages"]

      get api_books_url, params: { per_page: 2, page: 3 }
      assert_equal 1, JSON.parse(response.body)["items"].size # 最終ページは端数
    end

    test "index は per_page 上限クランプ・page 下限1にする" do
      get api_books_url, params: { per_page: 9999, page: 0 }
      pagination = JSON.parse(response.body)["pagination"]
      assert_equal 200, pagination["per_page"]
      assert_equal 1, pagination["page"]
    end

    test "index は他ユーザーの本を含まない（所有者スコープ）" do
      others = users(:other).books.create!(title: "他人の本")
      get api_books_url
      ids = JSON.parse(response.body)["items"].map { |b| b["id"] }
      assert_not_includes ids, others.id
    end

    test "show は他ユーザーの本だと 404" do
      others = users(:other).books.create!(title: "他人の本")
      get api_book_url(others)
      assert_response :not_found
    end

    test "show は書籍を返す" do
      get api_book_url(@book)
      assert_response :success
      assert_equal @book.title, JSON.parse(response.body)["title"]
    end

    test "show は存在しない id で 404（日本語のメッセージ）" do
      get api_book_url(id: 0)
      assert_response :not_found
      assert_equal [ "本が見つかりません" ], JSON.parse(response.body)["errors"]
    end

    test "create は書籍を作成して 201" do
      assert_difference "Book.count", 1 do
        post api_books_url, params: { book: { title: "新しい本", status: "want_to_read" } }
      end
      assert_response :created
      assert_equal "新しい本", JSON.parse(response.body)["title"]
    end

    test "create は title 無しで 422" do
      assert_no_difference "Book.count" do
        post api_books_url, params: { book: { title: "" } }
      end
      assert_response :unprocessable_content
      assert_equal [ "タイトルを入力してください" ], JSON.parse(response.body)["errors"]
    end

    test "create は不正な status で 422（例外ではなく検証エラー）" do
      assert_no_difference "Book.count" do
        post api_books_url, params: { book: { title: "x", status: "flying" } }
      end
      assert_response :unprocessable_content
      assert JSON.parse(response.body)["errors"].any? { |msg| msg == "ステータスは一覧にありません" }
    end

    test "create は book キーが無いと 400" do
      assert_no_difference "Book.count" do
        post api_books_url, params: { title: "x" }
      end
      assert_response :bad_request
    end

    test "create は genre / media_type を保存し、JSON に含む" do
      post api_books_url, params: { book: { title: "雑誌サンプル", genre: "liberal_arts", media_type: "magazine" } }
      assert_response :created
      body = JSON.parse(response.body)
      assert_equal "liberal_arts", body["genre"]
      assert_equal "magazine", body["media_type"]
    end

    test "genre / media_type 未指定なら既定値になる" do
      post api_books_url, params: { book: { title: "既定サンプル" } }
      assert_response :created
      body = JSON.parse(response.body)
      assert_equal "other", body["genre"]
      assert_equal "book", body["media_type"]
    end

    test "create は不正な genre で 422" do
      assert_no_difference "Book.count" do
        post api_books_url, params: { book: { title: "x", genre: "sci_fi" } }
      end
      assert_response :unprocessable_content
    end

    test "create は tags を保存し、JSON に名称配列で含む" do
      post api_books_url, params: { book: { title: "タグ本", tags: [ "名著", "入門" ] } }
      assert_response :created
      assert_equal %w[名著 入門], JSON.parse(response.body)["tags"]
    end

    test "index / show の JSON は tags を含む" do
      @book.tags << Tag.create!(name: "既読")
      get api_book_url(@book)
      assert_includes JSON.parse(response.body)["tags"], "既読"
    end

    test "JSON は導出日付フィールドを含み、作成した状態の日付が入る" do
      post api_books_url, params: { book: { title: "d", status: "reading" } }
      assert_response :created
      body = JSON.parse(response.body)
      assert body.key?("started_on")
      assert body.key?("duration_days")
      assert_equal Date.current.to_s, body["started_on"]
    end

    test "update で tags を差し替えられる" do
      @book.update!(tag_names: [ "旧" ])
      patch api_book_url(@book), params: { book: { tags: [ "新A", "新B" ] } }
      assert_response :success
      assert_equal %w[新A 新B], @book.reload.tags.map(&:name)
    end

    test "update は属性を更新する" do
      patch api_book_url(@book), params: { book: { status: "finished", rating: 5 } }
      assert_response :success
      @book.reload
      assert_equal "finished", @book.status
      assert_equal 5, @book.rating
    end

    test "update は不正値で 422" do
      patch api_book_url(@book), params: { book: { rating: 99 } }
      assert_response :unprocessable_content
    end

    test "destroy は書籍を削除して 204" do
      assert_difference "Book.count", -1 do
        delete api_book_url(@book)
      end
      assert_response :no_content
    end

    test "destroy はその本だけに付いていたタグの隠した候補を消し、ほかの本にも付いているタグは残す" do
      only_here = Tag.create!(name: "この本だけ")
      shared = Tag.create!(name: "ほかの本にも")
      @book.tags << [ only_here, shared ]
      books(:want_to_read_sample).tags << shared
      @owner.hidden_tags.create!(name: "この本だけ")
      @owner.hidden_tags.create!(name: "ほかの本にも")
      @owner.hidden_tags.create!(name: "本に付いていない")

      delete api_book_url(@book)

      assert_response :no_content
      assert_equal %w[ほかの本にも 本に付いていない], @owner.hidden_tags.pluck(:name).sort
    end

    test "destroy はほかのユーザーの隠した候補に影響しない" do
      tag = Tag.create!(name: "共有タグ")
      @book.tags << tag
      other = users(:other)
      other.hidden_tags.create!(name: "共有タグ")

      delete api_book_url(@book)

      assert_response :no_content
      assert other.hidden_tags.exists?(name: "共有タグ")
    end

    # 外部 API（openBD）の呼び出しをブロック内だけ固定値に差し替える。問い合わせた回数を返す
    # （IsbnLookup が取っておいた結果を使うときは呼ばれない。#374）
    def stub_openbd_fetch(result)
      calls = 0
      original = OpenbdClient.method(:lookup)
      OpenbdClient.define_singleton_method(:lookup) do |*|
        calls += 1
        OpenbdClient::Result.new(result ? :found : :not_found, result)
      end
      yield
      calls
    ensure
      OpenbdClient.define_singleton_method(:lookup, original)
    end

    # 表紙の取得（Google Books）もブロック内だけ固定値に。本物の Google には問い合わせない
    # （開発で GOOGLE_BOOKS_API_KEY を設定していても、テストが外に出ないように）。問い合わせた回数を返す
    def stub_google_cover(url)
      calls = 0
      original = GoogleBooksClient.method(:lookup)
      GoogleBooksClient.define_singleton_method(:lookup) do |*, **|
        calls += 1
        GoogleBooksClient::Result.new(url ? :found : :not_found, url)
      end
      yield
      calls
    ensure
      GoogleBooksClient.define_singleton_method(:lookup, original)
    end

    test "lookup は openBD の結果と形態判定を返す" do
      cover = "https://books.google.com/books/content?id=abc&printsec=frontcover&img=1&zoom=1"
      stub_openbd_fetch({ title: "リーダブルコード", author: "Dustin Boswell" }) do
        stub_google_cover(cover) { get lookup_api_books_url, params: { isbn: "978-4-87311-565-8" } }
      end
      assert_response :success
      body = JSON.parse(response.body)
      assert_equal "9784873115658", body["isbn"]
      assert_equal true, body["found"]
      assert_equal "リーダブルコード", body["title"]
      assert_equal "book", body["media_type"]
      assert_equal cover, body["cover_url"]
    end

    test "lookup は該当なしでも found:false と形態判定を返す（雑誌）" do
      stub_openbd_fetch(nil) do
        stub_google_cover(nil) { get lookup_api_books_url, params: { isbn: "4910000000000" } }
      end
      assert_response :success
      body = JSON.parse(response.body)
      assert_equal false, body["found"]
      assert_nil body["title"]
      assert_equal "magazine", body["media_type"]
      assert_nil body["cover_url"]
    end

    test "create / update で ISBN と表紙の URL を保存し、JSON に含む（空にすると消える）" do
      cover = "https://books.google.com/books/content?id=abc&img=1&zoom=1"
      post api_books_url, params: { book: { title: "リーダブルコード", isbn: "978-4-87311-565-8", cover_url: cover } }
      assert_response :created
      created = JSON.parse(response.body)
      assert_equal "9784873115658", created["isbn"]
      assert_equal cover, created["cover_url"]

      patch api_book_url(created["id"]), params: { book: { isbn: "", cover_url: "" } }
      assert_response :success
      updated = JSON.parse(response.body)
      assert_nil updated["isbn"]
      assert_nil updated["cover_url"]
    end

    test "Google 以外の表紙の URL は 422" do
      post api_books_url, params: { book: { title: "x", cover_url: "https://evil.example.com/a.jpg" } }
      assert_response :unprocessable_content
      assert_includes JSON.parse(response.body)["errors"], "表紙の画像は不正な値です"
    end

    test "lookup は同じ ISBN の 2 回目は openBD・Google に問い合わせず、取っておいた結果を返す" do
      cover = "https://books.google.com/books/content?id=abc&printsec=frontcover&img=1&zoom=1"
      bodies = []
      openbd_calls = stub_openbd_fetch({ title: "リーダブルコード", author: "Dustin Boswell" }) do
        google_calls = stub_google_cover(cover) do
          2.times do
            get lookup_api_books_url, params: { isbn: "978-4-87311-565-8" }
            bodies << JSON.parse(response.body)
          end
        end
        assert_equal 1, google_calls
      end
      assert_equal 1, openbd_calls
      assert_equal bodies.first, bodies.last
      assert_equal cover, bodies.last["cover_url"]
      assert_equal "リーダブルコード", bodies.last["title"]
    end

    test "lookup は不正な ISBN で 422" do
      get lookup_api_books_url, params: { isbn: "123" }
      assert_response :unprocessable_content
    end

    test "reorder は渡した id 順に position を保存する" do
      a = @owner.books.create!(title: "A")
      b = @owner.books.create!(title: "B")
      c = @owner.books.create!(title: "C")
      patch reorder_api_books_url, params: { ids: [ c.id, a.id, b.id ] }
      assert_response :no_content
      assert_equal 0, c.reload.position
      assert_equal 1, a.reload.position
      assert_equal 2, b.reload.position
    end

    test "reorder は空配列なら 204 で何もしない" do
      patch reorder_api_books_url, params: { ids: [] }
      assert_response :no_content
    end

    test "reorder は他ユーザーの本を更新しない" do
      mine = @owner.books.create!(title: "自分の本")
      others = users(:other).books.create!(title: "他人の本", position: 99)
      patch reorder_api_books_url, params: { ids: [ others.id, mine.id ] }
      assert_response :no_content
      assert_equal 99, others.reload.position # 他人の本は不変
      assert_equal 1, mine.reload.position # 自分の本だけ 0..n-1 で採番
    end

    test "index は position 昇順（未設定は後ろ）で返る" do
      Book.delete_all
      old = @owner.books.create!(title: "古い未設定")
      a = @owner.books.create!(title: "後で1番")
      b = @owner.books.create!(title: "後で2番")
      patch reorder_api_books_url, params: { ids: [ b.id, a.id ] }
      get api_books_url
      ids = JSON.parse(response.body)["items"].map { |x| x["id"] }
      assert_equal [ b.id, a.id, old.id ], ids # position 付き→未設定の順
    end

    test "index は offset 指定でその位置から返す（page より優先）" do
      Book.delete_all
      books = 5.times.map { |i| @owner.books.create!(title: "本#{i}", position: i) }
      get api_books_url, params: { offset: 3, per_page: 2, page: 1 }
      body = JSON.parse(response.body)
      assert_equal books[3..4].map(&:id), body["items"].map { |x| x["id"] }
      assert_equal 5, body["pagination"]["total"]
    end

    # 読了カラムの並び替え用に、状態へ入った日を指定して作る
    def create_finished_book_with_dates(title, started:, finished:, rating: nil)
      book = @owner.books.create!(title: title, status: :finished, rating: rating)
      book.status_events.delete_all
      book.status_events.create!(status: :reading, occurred_on: started) if started
      book.status_events.create!(status: :finished, occurred_on: finished) if finished
      book
    end

    test "index は sort=finished_on&dir=desc で読了日の新しい順（値なしは末尾）" do
      Book.delete_all
      old = create_finished_book_with_dates("古い", started: nil, finished: Date.new(2026, 1, 1))
      none = create_finished_book_with_dates("日付なし", started: nil, finished: nil)
      recent = create_finished_book_with_dates("新しい", started: nil, finished: Date.new(2026, 5, 1))
      get api_books_url, params: { status: "finished", sort: "finished_on", dir: "desc" }
      assert_equal [ recent.id, old.id, none.id ], JSON.parse(response.body)["items"].map { |x| x["id"] }
    end

    test "index は sort=rating（昇順）と sort=duration_days で並ぶ" do
      Book.delete_all
      long = create_finished_book_with_dates("長い", started: Date.new(2026, 1, 1), finished: Date.new(2026, 1, 31), rating: 5)
      short = create_finished_book_with_dates("短い", started: Date.new(2026, 2, 1), finished: Date.new(2026, 2, 3), rating: 2)
      unrated = create_finished_book_with_dates("未評価", started: nil, finished: Date.new(2026, 3, 1))

      get api_books_url, params: { sort: "rating", dir: "asc" }
      assert_equal [ short.id, long.id, unrated.id ], JSON.parse(response.body)["items"].map { |x| x["id"] }

      get api_books_url, params: { sort: "duration_days", dir: "desc" }
      assert_equal [ long.id, short.id, unrated.id ], JSON.parse(response.body)["items"].map { |x| x["id"] }
    end

    test "index の sort は同値をタイトル順に並べ、手動順（position）を混ぜない" do
      Book.delete_all
      same_day = Date.new(2026, 9, 23)
      c = create_finished_book_with_dates("う", started: nil, finished: same_day)
      a = create_finished_book_with_dates("あ", started: nil, finished: same_day)
      b = create_finished_book_with_dates("い", started: nil, finished: same_day)
      c.update!(position: 0)
      a.update!(position: 2)
      b.update!(position: 1)
      get api_books_url, params: { status: "finished", sort: "finished_on", dir: "desc" }
      assert_equal [ a.id, b.id, c.id ], JSON.parse(response.body)["items"].map { |x| x["id"] }
    end

    test "index は不正な sort を無視して既定の並びで返す" do
      get api_books_url, params: { sort: "title; DROP TABLE books", dir: "desc" }
      assert_response :success
      assert_equal Book.count, JSON.parse(response.body)["items"].size
    end

    test "reorder は同じ status の未送信の本を既存順のまま後ろに詰める" do
      Book.delete_all
      a, b, c, d = %w[A B C D].each_with_index.map { |t, i| @owner.books.create!(title: t, position: i) }
      moved = @owner.books.create!(title: "移動してきた本", position: 0)
      # フロントは読み込み済みの先頭 2 件＋移動した本だけ送る（詰めないと C と moved が position 2 で衝突し C が先になる）
      patch reorder_api_books_url, params: { ids: [ a.id, b.id, moved.id ] }
      assert_response :no_content
      get api_books_url, params: { status: "want_to_read" }
      assert_equal [ a.id, b.id, moved.id, c.id, d.id ],
        JSON.parse(response.body)["items"].map { |x| x["id"] }
    end

    # 読了日（最初に読了になった日）が finished_on の読了本を作る
    def create_finished_book(finished_on, user: @owner, genre: :other, author: nil)
      book = user.books.create!(title: "読了 #{finished_on}", status: :finished, genre: genre, author: author)
      book.status_events.where(status: :finished).update_all(occurred_on: finished_on)
      book
    end

    test "stats は今年・今月の読了冊数を返す（去年・先月・読了でない本・他人の本は数えない）" do
      travel_to Date.new(2026, 6, 15) do
        create_finished_book(Date.new(2026, 6, 1))   # 今月
        create_finished_book(Date.new(2026, 6, 30))  # 今月（月末）
        create_finished_book(Date.new(2026, 5, 31))  # 先月（今年には入る）
        create_finished_book(Date.new(2025, 12, 31)) # 去年
        create_finished_book(Date.new(2026, 6, 10), user: users(:other)) # 他人の本
        @owner.books.create!(title: "読書中", status: :reading)

        get stats_api_books_url
        assert_response :success
        body = JSON.parse(response.body)
        assert_equal 3, body["finished_this_year"]
        assert_equal 2, body["finished_this_month"]
        assert_equal [ 0, 0, 0, 0, 1, 2, 0, 0, 0, 0, 0, 0 ], body["finished_by_month"] # 5 月 1 冊・6 月 2 冊
        assert_equal 4, body["finished_total"] # これまで＝去年の分も入る（他人の本・読書中は入らない）
      end
    end

    test "stats は今年の読了をジャンル別に数える（6 ジャンルすべて・去年と他人の本は入れない）" do
      travel_to Date.new(2026, 6, 15) do
        create_finished_book(Date.new(2026, 6, 1), genre: :it_tech)
        create_finished_book(Date.new(2026, 2, 1), genre: :it_tech)
        create_finished_book(Date.new(2026, 3, 1), genre: :classic_novel)
        create_finished_book(Date.new(2025, 12, 31), genre: :it_tech) # 去年
        create_finished_book(Date.new(2026, 6, 10), user: users(:other), genre: :it_tech) # 他人の本

        get stats_api_books_url
        assert_equal(
          { "classic_novel" => 1, "liberal_arts" => 0, "health_body" => 0, "practical" => 0, "other" => 0, "it_tech" => 2 },
          JSON.parse(response.body)["finished_by_genre"]
        )
      end
    end

    test "stats は選んだ年のよく読んだ著者を、冊数の多い順（同じなら名前順）に上位 5 人まで返す" do
      travel_to Date.new(2026, 6, 15) do
        3.times { |i| create_finished_book(Date.new(2026, 1, i + 1), author: "夏目漱石") }
        2.times { |i| create_finished_book(Date.new(2026, 2, i + 1), author: "森鴎外") }
        %w[芥川龍之介 太宰治 宮沢賢治 樋口一葉].each { |name| create_finished_book(Date.new(2026, 3, 1), author: name) }
        create_finished_book(Date.new(2026, 4, 1))                                  # 著者なし（数えない）
        create_finished_book(Date.new(2026, 4, 2), author: "")                      # 著者が空（数えない）
        create_finished_book(Date.new(2025, 12, 31), author: "森鴎外")               # 去年
        create_finished_book(Date.new(2026, 5, 1), user: users(:other), author: "森鴎外") # 他人の本

        get stats_api_books_url
        authors = JSON.parse(response.body)["top_authors"]
        assert_equal [ [ "夏目漱石", 3 ], [ "森鴎外", 2 ] ], authors.first(2).map { |a| [ a["author"], a["count"] ] }
        # 1 冊ずつの 4 人のうち、名前順の 3 人まで（全部で 5 人）
        assert_equal 5, authors.size
        assert_equal %w[芥川龍之介 太宰治 宮沢賢治 樋口一葉].sort.first(3), authors.last(3).map { |a| a["author"] }

        get stats_api_books_url, params: { year: 2025 }
        assert_equal [ { "author" => "森鴎外", "count" => 1 } ], JSON.parse(response.body)["top_authors"]
      end
    end

    test "stats は前の年（選んだ年の 1 つ前）の冊数と月ごとを返す" do
      travel_to Date.new(2026, 6, 15) do
        create_finished_book(Date.new(2026, 2, 1))
        create_finished_book(Date.new(2025, 2, 10))
        create_finished_book(Date.new(2025, 2, 20))
        create_finished_book(Date.new(2025, 12, 31))
        create_finished_book(Date.new(2024, 7, 1))
        create_finished_book(Date.new(2025, 3, 1), user: users(:other)) # 他人の本

        get stats_api_books_url
        body = JSON.parse(response.body)
        assert_equal 3, body["finished_in_previous_year"]
        assert_equal [ 0, 2, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1 ], body["previous_year_by_month"]
        assert_equal [ 0, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0 ], body["finished_by_month"]

        # 2025 年を選ぶと、比べる年は 2024 年
        get stats_api_books_url, params: { year: 2025 }
        body = JSON.parse(response.body)
        assert_equal 1, body["finished_in_previous_year"]
        assert_equal 1, body["previous_year_by_month"][6]
      end
    end

    test "stats の今年・今月は日本時間で決める（UTC では前の年の大みそかでも、日本時間の元日なら今年）" do
      travel_to Time.utc(2025, 12, 31, 20, 0) do # 日本時間 2026-01-01 05:00
        @owner.books.create!(title: "元日の朝に読了", status: :finished)
        get stats_api_books_url
        body = JSON.parse(response.body)
        assert_equal [ 1, 1 ], body.values_at("finished_this_year", "finished_this_month")
        assert_equal 1, body["finished_by_month"][0] # 1 月
      end
    end

    test "stats は最初に読了になった日で数える（読み直して今月また読了にしても今月に入らない）" do
      travel_to Date.new(2026, 6, 15) do
        book = create_finished_book(Date.new(2025, 3, 1))
        book.status_events.create!(status: :finished, occurred_on: Date.new(2026, 6, 10))

        get stats_api_books_url
        body = JSON.parse(response.body)
        assert_equal [ 0, 0 ], body.values_at("finished_this_year", "finished_this_month")
        assert_equal Array.new(12, 0), body["finished_by_month"]
        assert_equal 1, body["finished_total"]
      end
    end

    test "stats は year で選んだ年の冊数・月ごと・ジャンル別を返し、今年・今月・これまでは変えない" do
      travel_to Date.new(2026, 6, 15) do
        create_finished_book(Date.new(2026, 6, 1), genre: :it_tech)
        create_finished_book(Date.new(2025, 3, 1), genre: :classic_novel)
        create_finished_book(Date.new(2025, 3, 20), genre: :classic_novel)
        create_finished_book(Date.new(2023, 1, 5))

        get stats_api_books_url, params: { year: 2025 }
        body = JSON.parse(response.body)
        assert_equal [ 2026, 2025, 2023 ], body["years"] # 読了した本がある年＋今年、新しい順
        assert_equal 2025, body["year"]
        assert_equal 2, body["finished_in_year"]
        assert_equal [ 0, 0, 2, 0, 0, 0, 0, 0, 0, 0, 0, 0 ], body["finished_by_month"]
        assert_equal 2, body["finished_by_genre"]["classic_novel"]
        assert_equal 0, body["finished_by_genre"]["it_tech"]
        assert_equal [ 1, 1, 4 ], body.values_at("finished_this_year", "finished_this_month", "finished_total")
      end
    end

    test "stats は year が無い・不正・読了の無い年なら今年を返す" do
      travel_to Date.new(2026, 6, 15) do
        create_finished_book(Date.new(2025, 3, 1))
        [ nil, "abc", "2024", "2026; DROP TABLE books" ].each do |year|
          get stats_api_books_url, params: { year: year }.compact
          body = JSON.parse(response.body)
          assert_equal 2026, body["year"], "year=#{year.inspect}"
          assert_equal [ 2026, 2025 ], body["years"]
        end
      end
    end

    test "export は自分の本をすべて CSV ファイルで返す（他人の本は入らない）" do
      users(:other).books.create!(title: "他人の本")
      travel_to Time.zone.local(2026, 10, 4, 9, 0) do
        get export_api_books_url
      end
      assert_response :success
      assert_equal "text/csv; charset=utf-8", response.media_type + "; charset=" + response.charset
      assert_includes response.headers["Content-Disposition"], "attachment"
      assert_includes response.headers["Content-Disposition"], "reading-board-books-20261004.csv"

      body = response.body.dup.force_encoding("UTF-8")
      assert body.start_with?("\uFEFF")
      rows = CSV.parse(body.delete_prefix("\uFEFF"))
      assert_equal BookCsvExporter::HEADERS, rows.first
      assert_equal @owner.books.order(:created_at, :id).pluck(:title), rows.drop(1).map(&:first)
      assert_equal @owner.books.count, rows.size - 1
      assert_not_includes rows.map(&:first), "他人の本"
    end

    test "import は dry_run なら件数だけ返して登録せず、本番は登録して件数を返す" do
      csv = "タイトル,著者\nリーダブルコード,Dustin Boswell\n新しい本,誰か\n" # 1 冊目は既存（fixture）なので飛ばす
      assert_no_difference "Book.count" do
        post import_api_books_url, params: { csv: csv, dry_run: true }, as: :json
      end
      assert_response :success
      assert_equal({ "to_create" => 1, "skipped" => [ { "line" => 2, "title" => "リーダブルコード" } ] }, JSON.parse(response.body))

      assert_difference "@owner.books.count", 1 do
        post import_api_books_url, params: { csv: csv, dry_run: false }, as: :json
      end
      assert_equal 1, JSON.parse(response.body)["created"]
    end

    test "import は間違った行があれば 422 で何も登録しない" do
      assert_no_difference "Book.count" do
        post import_api_books_url, params: { csv: "タイトル,評価\n良い本,3\n悪い本,9\n" }, as: :json
      end
      assert_response :unprocessable_content
      assert_equal [ "3 行目：評価は 1〜5 の数字か空欄にしてください（「9」は使えません）" ], JSON.parse(response.body)["errors"]
    end

    test "import は未ログインだと 401" do
      delete api_session_url
      post import_api_books_url, params: { csv: "タイトル\nx\n" }, as: :json
      assert_response :unauthorized
    end

    test "export は未ログインだと 401" do
      delete api_session_url
      get export_api_books_url
      assert_response :unauthorized
    end

    test "stats は未ログインだと 401" do
      delete api_session_url
      get stats_api_books_url
      assert_response :unauthorized
    end

    # GoogleBooksClient.lookup を差し替える（ISBN → :found / :not_found / :limited など）
    def stub_google_lookup(statuses)
      original = GoogleBooksClient.method(:lookup)
      GoogleBooksClient.define_singleton_method(:lookup) do |isbn, **|
        status = statuses.fetch(isbn)
        GoogleBooksClient::Result.new(status, status == :found ? "https://books.google.com/books/content?id=x" : nil)
      end
      yield
    ensure
      GoogleBooksClient.define_singleton_method(:lookup, original)
    end

    test "missing_covers は ISBN があって表紙が無い自分の本の冊数を返す" do
      get missing_covers_api_books_url
      base = JSON.parse(response.body)["count"] # fixture の本の分
      @owner.books.create!(title: "表紙なし", isbn: "9784000000001")
      users(:other).books.create!(title: "他人の本", isbn: "9784000000002")
      get missing_covers_api_books_url
      assert_response :success
      assert_equal base + 1, JSON.parse(response.body)["count"]
    end

    test "fetch_covers は表紙を付け、続きの after_id と残りを返す" do
      book = @owner.books.create!(title: "表紙なし", isbn: "9784000000001")
      after_id = book.id - 1
      stub_google_lookup("9784000000001" => :found) do
        post fetch_covers_api_books_url, params: { after_id: after_id }, as: :json
      end
      assert_response :success
      body = JSON.parse(response.body)
      assert_equal 1, body["updated"]
      assert_equal book.id, body["last_id"]
      assert_nil body["stopped"]
      assert_nil body["message"]
      assert_equal "https://books.google.com/books/content?id=x", book.reload.cover_url
    end

    test "fetch_covers は上限で止まったら理由と残りの冊数を知らせる" do
      book = @owner.books.create!(title: "表紙なし", isbn: "9784000000001")
      stub_google_lookup("9784000000001" => :limited) do
        post fetch_covers_api_books_url, params: { after_id: book.id - 1 }, as: :json
      end
      body = JSON.parse(response.body)
      assert_equal "limited", body["stopped"]
      assert_equal "Google の 1 日の回数の上限に達したので止めました。残り 1 冊は、明日以降にもう一度押してください", body["message"]
    end

    test "missing_covers・fetch_covers は未ログインだと 401" do
      delete api_session_url
      get missing_covers_api_books_url
      assert_response :unauthorized
      post fetch_covers_api_books_url, as: :json
      assert_response :unauthorized
    end
  end
end
