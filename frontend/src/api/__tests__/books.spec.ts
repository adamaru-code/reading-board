import { describe, it, expect, vi } from 'vitest'
import { getBookStats, importBooks, listAllBooks, listBooks } from '../books'
import type { Book } from '../../types/book'

const book = (id: number) => ({ id, title: `本${id}` }) as Book

describe('listAllBooks', () => {
  it('total_pages 分のページを順に取得して結合する', async () => {
    const pages: Record<string, Book[]> = { '1': [book(1), book(2)], '2': [book(3)] }
    const fetchMock = vi.fn(async (url: string) => {
      const page = new URL(url, 'http://localhost').searchParams.get('page') ?? '1'
      return new Response(
        JSON.stringify({
          items: pages[page],
          pagination: { page: Number(page), per_page: 100, total: 3, total_pages: 2 },
        }),
      )
    })
    vi.stubGlobal('fetch', fetchMock)

    const books = await listAllBooks({ status: 'finished' })

    expect(books.map((b) => b.id)).toEqual([1, 2, 3])
    expect(fetchMock).toHaveBeenCalledTimes(2)
    expect(fetchMock.mock.calls[1][0]).toContain('status=finished')
    expect(fetchMock.mock.calls[1][0]).toContain('page=2')
  })
})

describe('listBooks', () => {
  it('offset・並び替えをクエリに載せ、未指定の page は送らない', async () => {
    const fetchMock = vi
      .fn()
      .mockResolvedValue(new Response(JSON.stringify({ items: [], pagination: {} })))
    vi.stubGlobal('fetch', fetchMock)

    await listBooks(
      { status: 'finished' },
      { offset: 40, perPage: 20, sort: 'finished_on', dir: 'desc' },
    )

    const url = new URL(fetchMock.mock.calls[0][0], 'http://localhost')
    expect(Object.fromEntries(url.searchParams)).toEqual({
      status: 'finished',
      offset: '40',
      per_page: '20',
      sort: 'finished_on',
      dir: 'desc',
    })
  })

  it('キーワード（q）とジャンル・タグをクエリに載せる', async () => {
    const fetchMock = vi
      .fn()
      .mockResolvedValue(new Response(JSON.stringify({ items: [], pagination: {} })))
    vi.stubGlobal('fetch', fetchMock)

    await listBooks({ q: 'リーダブル', genre: 'it_tech', tag: '名著' })

    const url = new URL(fetchMock.mock.calls[0][0], 'http://localhost')
    expect(url.searchParams.get('q')).toBe('リーダブル')
    expect(url.searchParams.get('genre')).toBe('it_tech')
    expect(url.searchParams.get('tag')).toBe('名著')
  })
})

describe('getBookStats', () => {
  it('GET /api/books/stats の結果をそのまま返す', async () => {
    const stats = { finished_this_year: 5, finished_this_month: 2, year: 2026 }
    const fetchMock = vi.fn().mockResolvedValue(new Response(JSON.stringify(stats)))
    vi.stubGlobal('fetch', fetchMock)

    expect(await getBookStats()).toEqual(stats)
    expect(new URL(fetchMock.mock.calls[0][0], 'http://localhost').pathname).toBe(
      '/api/books/stats',
    )
  })
})

describe('getBookStats の年', () => {
  it('年を渡すと ?year= を付け、省くと付けない', async () => {
    const fetchMock = vi
      .fn()
      .mockImplementation(async () => new Response(JSON.stringify({ year: 2025 })))
    vi.stubGlobal('fetch', fetchMock)

    await getBookStats(2025)
    await getBookStats()
    const urls = fetchMock.mock.calls.map((c) => new URL(c[0], 'http://localhost'))
    expect(urls[0].searchParams.get('year')).toBe('2025')
    expect(urls[1].searchParams.has('year')).toBe(false)
  })
})

describe('importBooks', () => {
  it('CSV の文字と dry_run を JSON で POST /api/books/import に送る', async () => {
    const fetchMock = vi
      .fn()
      .mockResolvedValue(new Response(JSON.stringify({ to_create: 1, skipped: [] })))
    vi.stubGlobal('fetch', fetchMock)

    await importBooks('タイトル\n本\n', true)
    const [url, init] = fetchMock.mock.calls[0]
    expect(new URL(url, 'http://localhost').pathname).toBe('/api/books/import')
    expect(init.method).toBe('POST')
    expect(JSON.parse(init.body)).toEqual({ csv: 'タイトル\n本\n', dry_run: true })
  })
})
