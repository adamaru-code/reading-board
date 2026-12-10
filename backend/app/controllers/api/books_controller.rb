module Api
  class BooksController < ApplicationController
    rescue_from ActiveRecord::RecordNotFound, with: :render_not_found

    # 既定の並び：position 昇順（未設定は後ろ）→ created_at → id（ページ境界を安定させる）
    DEFAULT_ORDER = "position IS NULL, position ASC, created_at ASC, id ASC".freeze
    # 統計の「よく読んだ著者」に出す人数
    TOP_AUTHORS = 5

    # 各状態に「最初に入った日」（Book#registered_on 等と同じ定義）の SQL
    def self.first_occurred_on_sql(status)
      "(SELECT MIN(e.occurred_on) FROM book_status_events e " \
        "WHERE e.book_id = books.id AND e.status = #{Book.statuses.fetch(status)})"
    end

    # sort パラメータ → 並び替え式（値が無い本は常に末尾、同値はタイトル順）
    SORT_EXPRESSIONS = {
      "registered_on" => first_occurred_on_sql("want_to_read"),
      "finished_on" => first_occurred_on_sql("finished"),
      "rating" => "rating",
      "duration_days" => "DATEDIFF(#{first_occurred_on_sql('finished')}, #{first_occurred_on_sql('reading')})"
    }.freeze

    # GET /api/books
    # status・genre（enum キー）・q（タイトル・著者・メモのどれかの部分一致）・author（著者の部分一致）・tag（名称）・
    # rating（1〜5＝その★以上 / unrated＝未評価）で絞り込める。併用は AND。
    # sort（SORT_EXPRESSIONS のキー）/ dir（asc|desc）で並び替え、page または offset ＋ per_page で分割する。
    def index
      books = current_user.books.includes(:tags, :status_events) # 所有者スコープ＋N+1 回避
      books = books.where(status: params[:status]) if valid_status?(params[:status])
      books = books.where(genre: params[:genre]) if valid_genre?(params[:genre])
      books = filter_by_rating(books, params[:rating])
      if params[:q].present?
        pattern = like_pattern(params[:q])
        books = books.where("title LIKE ? OR author LIKE ? OR memo LIKE ?", pattern, pattern, pattern)
      end
      books = books.where("author LIKE ?", like_pattern(params[:author])) if params[:author].present?
      # タグは名称で完全一致。includes と二重 JOIN しないよう id サブクエリで絞る
      if params[:tag].present?
        books = books.where(id: Book.joins(:tags).where(tags: { name: params[:tag] }))
      end
      total = books.count
      per_page = pagination_per_page
      offset = pagination_offset(per_page)
      items = books.order(Arel.sql(order_clause)).limit(per_page).offset(offset)

      render json: {
        items: items.map { |book| book_json(book) },
        pagination: {
          page: (offset / per_page) + 1,
          per_page: per_page,
          total: total,
          total_pages: total.zero? ? 0 : (total.to_f / per_page).ceil
        }
      }
    end

    # GET /api/books/:id
    def show
      render json: book_json(find_book)
    end

    # GET /api/books/stats?year=YYYY
    # 今「読了」の本を数える（統計画面・読了一覧の見出し）。日付は読了日（最初に読了になった日。日本時間）。絞り込みには連動しない
    # - 今年・今月・これまで（finished_this_year / finished_this_month / finished_total）：year に関係なくいつも同じ
    # - 選んだ年（year。無い・不正なら今年）：その年の冊数・月ごと（1〜12 月の 12 個）・ジャンル別（6 ジャンル、0 冊も含む）・
    #   よく読んだ著者（top_authors：上位 TOP_AUTHORS 人。著者が空の本は数えない。#376）
    # - 前の年（year の 1 つ前）：冊数（finished_in_previous_year）と月ごと（previous_year_by_month）。比べるため（#378）
    # - years：選べる年（読了した本がある年＋今年、新しい順）
    def stats
      today = Date.current
      finished_on = first_finished_on_by_book
      years = (finished_on.values.map(&:year) + [ today.year ]).uniq.sort.reverse
      year = stats_year(years, today.year)
      in_year = finished_on.select { |_book_id, date| date.year == year }
      in_previous_year = finished_on.values.select { |date| date.year == year - 1 }
      this_year = finished_on.values.select { |date| date.year == today.year }
      render json: {
        finished_total: current_user.books.finished.count,
        finished_this_year: this_year.size,
        finished_this_month: this_year.count { |date| date.month == today.month },
        years: years,
        year: year,
        finished_in_year: in_year.size,
        finished_by_month: count_by_month(in_year.values),
        finished_in_previous_year: in_previous_year.size,
        previous_year_by_month: count_by_month(in_previous_year),
        finished_by_genre: Book.genres.keys.index_with(0)
          .merge(current_user.books.where(id: in_year.keys).group(:genre).count),
        top_authors: top_authors(in_year.keys)
      }
    end

    # GET /api/books/export
    # 自分の本をすべて CSV ファイルで返す（絞り込みは使わない。登録順）。ファイル名の日付は日本時間の今日
    def export
      books = current_user.books.includes(:tags, :status_events).order(:created_at, :id)
      send_data BookCsvExporter.call(books),
        type: "text/csv; charset=utf-8",
        disposition: "attachment",
        filename: "reading-board-books-#{Date.current.strftime('%Y%m%d')}.csv"
    end

    # POST /api/books/import { csv: "…", dry_run: true|false }
    # CSV の本をまとめて登録する（BookCsvImporter）。間違った行があれば何も登録せず 422。
    # dry_run は登録せず { to_create, skipped } を返し、本番は { created, skipped } を返す
    def import
      result = BookCsvImporter.new(current_user, params.require(:csv)).call(dry_run: dry_run?)
      return render json: { errors: result.errors }, status: :unprocessable_content unless result.ok

      count_key = dry_run? ? :to_create : :created
      render json: { count_key => result.to_create, skipped: result.skipped }
    end

    # GET /api/books/missing_covers
    # ISBN があって表紙が無い自分の本の冊数（アカウント画面の「表紙」で、取得する前に見せる）
    def missing_covers
      render json: { count: BookCoverFetcher.new(current_user).targets.count }
    end

    # POST /api/books/fetch_covers { after_id }
    # 表紙をまとめて付ける（最大 BookCoverFetcher::BATCH_SIZE 冊）。画面は last_id を after_id に渡して、残りが 0 か止まるまで繰り返す。
    # 止まったとき（Google の上限・鍵なし・失敗）は stopped と、使う人に見せる message を返す
    def fetch_covers
      result = BookCoverFetcher.new(current_user).call(after_id: params[:after_id].to_i)
      render json: result.to_h.merge(
        message: result.stopped && I18n.t("api.errors.fetch_covers.#{result.stopped}", count: result.remaining)
      )
    end

    # GET /api/books/lookup?isbn=
    # openBD を照会し、フォーム自動入力用に書誌情報を返す
    def lookup
      isbn = OpenbdClient.normalize(params[:isbn])
      unless OpenbdClient.valid?(isbn)
        return render json: { errors: [ I18n.t("api.errors.invalid_isbn") ] }, status: :unprocessable_content
      end

      # 書誌・表紙は IsbnLookup に取っておいた結果があれば使い、無ければ openBD・Google Books に問い合わせる（#374）
      info = IsbnLookup.bibliography(isbn)
      render json: {
        isbn: isbn,
        found: info.present?,
        title: info && info[:title],
        author: info && info[:author],
        media_type: OpenbdClient.media_type_for(isbn),
        # 表紙は Google Books から（鍵が無い・画像が無いときは nil）。題名・著者は ISBN で見つからないときの予備の探し方に使う
        cover_url: IsbnLookup.cover(isbn, title: info && info[:title], author: info && info[:author]).url
      }
    end

    # POST /api/books
    def create
      book = current_user.books.new(book_params)
      if book.save
        render json: book_json(book), status: :created
      else
        render_unprocessable(book)
      end
    end

    # PATCH/PUT /api/books/:id
    def update
      book = find_book
      if book.update(book_params)
        render json: book_json(book)
      else
        render_unprocessable(book)
      end
    end

    # DELETE /api/books/:id
    def destroy
      book = find_book
      tag_names = book.tags.pluck(:name)
      Book.transaction do
        book.destroy!
        current_user.forget_hidden_tags_no_longer_used(tag_names)
      end
      head :no_content
    end

    # PATCH /api/books/reorder
    # 渡された id 順に position を 0..n-1 で保存（カラム内の並び順）。
    # フロントはページングで読み込み済みの分しか送れないため、同じ status の残りの本は
    # 既存の並びのまま n.. に詰める（位置の重複で順序が崩れないように）
    def reorder
      ids = Array(params[:ids]).map(&:to_i).uniq
      return head :no_content if ids.empty?

      books = current_user.books
      statuses = books.where(id: ids).distinct.pluck(:status)
      rest_ids =
        if statuses.one?
          books.where(status: statuses.first).where.not(id: ids).order(Arel.sql(DEFAULT_ORDER)).pluck(:id)
        else
          []
        end
      ordered = ids + rest_ids

      # id → position を CASE 式で 1 クエリ更新（所有者スコープ）。
      # SQL を文字列で組み立てず Arel で作る（値は Arel がクォートする）
      position_case = Arel::Nodes::Case.new(Book.arel_table[:id])
      ordered.each_with_index { |id, index| position_case.when(id).then(index) }
      books.where(id: ordered).update_all(position: position_case)
      head :no_content
    end

    private

    def find_book
      current_user.books.find(params[:id])
    end


    def book_params
      # Rails 8 の params.expect：book キーが無い・形が違う場合は 400（ParameterMissing）
      permitted = params.expect(
        book: [ :title, :author, :status, :rating, :memo, :position, :genre, :media_type, :isbn, :cover_url, tags: [] ]
      )
      # API の tags(名称配列) はモデルの tag_names= で受ける
      permitted[:tag_names] = permitted.delete(:tags) if permitted.key?(:tags)
      permitted
    end

    # enum に存在するキーのみ絞り込み条件に使う（不正値は無視）
    def valid_status?(status)
      status.present? && Book.statuses.key?(status)
    end

    def valid_genre?(genre)
      genre.present? && Book.genres.key?(genre)
    end

    # rating=1〜5 はその★以上、unrated は未評価（空または 0）。ほかの値は絞り込まない
    def filter_by_rating(books, rating)
      case rating
      when "unrated" then books.where(rating: [ nil, 0 ])
      when /\A[1-5]\z/ then books.where(rating: rating.to_i..)
      else books
      end
    end

    def dry_run?
      ActiveModel::Type::Boolean.new.cast(params[:dry_run]) == true
    end

    # 統計：読了日を 1〜12 月の 12 個の冊数にする
    def count_by_month(dates)
      dates.each_with_object(Array.new(12, 0)) { |date, counts| counts[date.month - 1] += 1 }
    end

    # 統計：よく読んだ著者。冊数の多い順、同じ冊数なら著者名の順に上位 TOP_AUTHORS 人
    # （著者の書き方が違えば別の人として数える。著者が空の本は数えない）
    def top_authors(book_ids)
      current_user.books.where(id: book_ids).where.not(author: [ nil, "" ]).group(:author).count
        .sort_by { |author, count| [ -count, author ] }
        .first(TOP_AUTHORS)
        .map { |author, count| { author: author, count: count } }
    end

    # 統計で表示する年。選べる年（years）に無い値・数字でない値は今年にする
    def stats_year(years, this_year)
      requested = Integer(params[:year], exception: false)
      years.include?(requested) ? requested : this_year
    end

    # 今「読了」の自分の本ごとの、最初に読了になった日（読了の履歴の最も古い日）。{ book_id => 日付 }
    def first_finished_on_by_book
      BookStatusEvent.finished.where(book_id: current_user.books.finished.select(:id))
        .group(:book_id).minimum(:occurred_on)
    end

    # 部分一致の LIKE パターン。入力の % や _ は「何にでも一致」ではなく文字として扱う
    def like_pattern(text)
      "%#{Book.sanitize_sql_like(text.to_s)}%"
    end

    # 取得開始位置。offset（0 以上）があれば優先し、無ければ page（1 以上）から求める。
    # offset はカード移動で件数がずれた後の「もっと見る」に使う
    def pagination_offset(per_page)
      return [ params[:offset].to_i, 0 ].max if params[:offset].present?

      ([ params[:page].to_i, 1 ].max - 1) * per_page
    end

    # sort 指定があればその式（値なしは末尾）→ 同値はタイトル順。
    # キーで並べる場合は手動順（position）を混ぜない（読了カラムは手動並び替えの対象外）
    def order_clause
      expression = SORT_EXPRESSIONS[params[:sort]]
      return DEFAULT_ORDER unless expression

      direction = params[:dir] == "desc" ? "DESC" : "ASC"
      "#{expression} IS NULL, #{expression} #{direction}, title ASC, id ASC"
    end

    # 1 ページ件数（既定 100・1〜200 にクランプ）
    def pagination_per_page
      requested = params[:per_page].presence&.to_i || 100
      requested.clamp(1, 200)
    end

    def book_json(book)
      {
        id: book.id,
        title: book.title,
        author: book.author,
        status: book.status,
        genre: book.genre,
        media_type: book.media_type,
        rating: book.rating,
        memo: book.memo,
        position: book.position,
        isbn: book.isbn,
        cover_url: book.cover_url,
        tags: book.tags.map(&:name),
        registered_on: book.registered_on,
        started_on: book.started_on,
        finished_on: book.finished_on,
        duration_days: book.duration_days,
        created_at: book.created_at,
        updated_at: book.updated_at
      }
    end

    def render_unprocessable(book)
      render json: { errors: book.errors.full_messages }, status: :unprocessable_content
    end

    def render_not_found
      render json: { errors: [ I18n.t("api.errors.book_not_found") ] }, status: :not_found
    end
  end
end
