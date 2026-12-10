import { describe, it, expect } from 'vitest'
import { mount } from '@vue/test-utils'
import StatsView from '../StatsView.vue'
import FinishedMonthlyChart from '../FinishedMonthlyChart.vue'
import FinishedGenreChart from '../FinishedGenreChart.vue'
import FinishedAuthorChart from '../FinishedAuthorChart.vue'
import type { BookStats } from '../../types/book'

const stats: BookStats = {
  finished_total: 128,
  finished_this_year: 42,
  years: [2026, 2025],
  year: 2026,
  finished_in_year: 42,
  finished_this_month: 3,
  finished_by_month: [4, 6, 3, 5, 2, 7, 4, 3, 5, 3, 0, 0],
  finished_in_previous_year: 0,
  previous_year_by_month: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
  finished_by_genre: {
    classic_novel: 8,
    liberal_arts: 12,
    health_body: 3,
    practical: 0,
    it_tech: 12,
    other: 7,
  },
  top_authors: [
    { author: '夏目漱石', count: 4 },
    { author: '森鴎外', count: 2 },
  ],
}
const today = new Date(2026, 9, 3) // 2026-10-03

describe('StatsView（統計）', () => {
  it('今年・今月・これまでの読了冊数を出す', () => {
    const wrapper = mount(StatsView, { props: { stats, today } })
    const tiles = wrapper.findAll('.tile').map((t) => t.text())
    expect(tiles).toEqual(['今年の読了42 冊', '今月の読了3 冊', 'これまでの読了128 冊'])
  })

  it('表示する年を選べ、選んだ年の冊数を出す。年を変えると change-year を伝える', async () => {
    const wrapper = mount(StatsView, { props: { stats, today } })
    const select = wrapper.find('.year-select select')
    expect(select.findAll('option').map((o) => o.text())).toEqual(['2026年', '2025年'])
    expect(wrapper.find('.year-count').text()).toBe('2026年の読了 42 冊')
    await select.setValue('2025')
    expect(wrapper.emitted('change-year')).toEqual([[2025]])
  })

  it('過去の年はグラフに今月を渡さない（12 か月すべて棒を出し、強調しない）', () => {
    const past = { ...stats, year: 2025, finished_in_year: 30 }
    const wrapper = mount(StatsView, { props: { stats: past, today } })
    const chart = wrapper.findComponent(FinishedMonthlyChart)
    expect(chart.props('year')).toBe(2025)
    expect(chart.props('currentMonth')).toBeUndefined()
    expect(wrapper.findComponent(FinishedGenreChart).props('year')).toBe(2025)
    expect(wrapper.find('.year-count').text()).toBe('2025年の読了 30 冊')
    // 今年なら今月（10 月）を渡す
    expect(
      mount(StatsView, { props: { stats, today } })
        .findComponent(FinishedMonthlyChart)
        .props('currentMonth'),
    ).toBe(10)
  })

  it('取得前は「読み込み中…」、失敗したらお知らせを出す', () => {
    expect(mount(StatsView, { props: { stats: null } }).text()).toContain('読み込み中…')
    const failed = mount(StatsView, { props: { stats: null, failed: true } })
    expect(failed.find('[role="alert"]').text()).toContain('統計を取得できませんでした')
  })
})

describe('FinishedMonthlyChart（月ごとの読了冊数）', () => {
  const mountChart = () =>
    mount(FinishedMonthlyChart, {
      props: { counts: stats.finished_by_month, year: 2026, currentMonth: 10 },
    })

  it('見出しに年を出し、1〜12 月の 12 本を並べる（読み上げ用に「6月 7冊」）', () => {
    const wrapper = mountChart()
    expect(wrapper.find('.chart-title').text()).toBe('2026年 月ごとの読了冊数')
    const months = wrapper.findAll('.month')
    expect(months).toHaveLength(12)
    expect(months[5].attributes('aria-label')).toBe('6月 7冊')
    expect(months[5].find('.count').text()).toBe('7')
  })

  it('いちばん多い月の棒を 100% にし、今月は強調、まだ来ていない月は冊数も棒も出さない', () => {
    const months = mountChart().findAll('.month')
    expect(months[5].find('.bar').attributes('style')).toContain('height: 100%')
    expect(months[0].find('.bar').attributes('style')).toContain('height: 57%') // 4 / 7
    expect(months[9].classes()).toContain('current')
    expect(months[10].classes()).toContain('future')
    expect(months[10].find('.count').text()).toBe('')
    expect(months[10].attributes('aria-label')).toBe('11月 まだ')
  })

  it('今月を渡さない（過去の年）と、12 か月すべて冊数と棒を出し、強調しない', () => {
    const wrapper = mount(FinishedMonthlyChart, {
      props: { counts: stats.finished_by_month, year: 2025 },
    })
    const months = wrapper.findAll('.month')
    expect(months.filter((m) => m.classes().includes('future'))).toHaveLength(0)
    expect(months.filter((m) => m.classes().includes('current'))).toHaveLength(0)
    expect(months[11].attributes('aria-label')).toBe('12月 0冊')
  })

  it('1 冊も無い年でも棒の高さは 0%（0 で割らない）', () => {
    const wrapper = mount(FinishedMonthlyChart, {
      props: { counts: Array(12).fill(0), year: 2026, currentMonth: 1 },
    })
    expect(wrapper.findAll('.month')[0].find('.bar').attributes('style')).toContain('height: 0%')
  })
})

describe('FinishedGenreChart（ジャンル別の読了冊数）', () => {
  const mountChart = () =>
    mount(FinishedGenreChart, { props: { counts: stats.finished_by_genre, year: 2026 } })

  it('見出しに年を出し、冊数の多い順に 6 ジャンルを並べる（同じ冊数ならいつものジャンル順。0 冊も出す）', () => {
    const wrapper = mountChart()
    expect(wrapper.find('.chart-title').text()).toBe('2026年 ジャンル別の読了冊数')
    expect(wrapper.findAll('.row').map((r) => r.attributes('aria-label'))).toEqual([
      '教養・人文・思想 12冊',
      'IT・技術 12冊',
      '古典・名作小説 8冊',
      'その他・未分類 7冊',
      '健康・身体 3冊',
      '実用・暮らし 0冊',
    ])
  })

  it('いちばん多いジャンルの棒を 100% にし、棒にジャンルの色（genre-*）を付ける', () => {
    const rows = mountChart().findAll('.row')
    expect(rows[0].find('.bar').attributes('style')).toContain('width: 100%')
    expect(rows[2].find('.bar').attributes('style')).toContain('width: 67%') // 8 / 12
    expect(rows[5].find('.bar').attributes('style')).toContain('width: 0%')
    expect(rows[0].find('.bar').classes()).toContain('genre-liberal_arts')
  })

  it('統計画面に月ごとのグラフと一緒に出る', () => {
    const wrapper = mount(StatsView, { props: { stats, today } })
    expect(wrapper.findComponent(FinishedMonthlyChart).exists()).toBe(true)
    expect(wrapper.findComponent(FinishedGenreChart).exists()).toBe(true)
  })

  it('よく読んだ著者を、多い人の棒を 100% にした長さで並べ、読み上げ用に「名前 N冊」を付ける', () => {
    const wrapper = mount(StatsView, { props: { stats, today } })
    const chart = wrapper.findComponent(FinishedAuthorChart)
    expect(chart.find('.chart-title').text()).toBe('2026年 よく読んだ著者')
    const rows = chart.findAll('.row')
    expect(rows.map((r) => r.attributes('aria-label'))).toEqual(['夏目漱石 4冊', '森鴎外 2冊'])
    expect(rows.map((r) => r.find('.bar').attributes('style'))).toEqual([
      'width: 100%;',
      'width: 50%;',
    ])
  })

  it('著者のある読了本が無ければ「まだありません」', () => {
    const chart = mount(FinishedAuthorChart, { props: { authors: [], year: 2026 } })
    expect(chart.find('.empty').text()).toBe('まだありません')
    expect(chart.find('.rows').exists()).toBe(false)
  })

  it('前の年に読了が無ければ、比べる棒・凡例・前の年の文を出さない（今までどおり）', () => {
    const wrapper = mount(StatsView, { props: { stats, today } })
    expect(wrapper.find('.previous-count').exists()).toBe(false)
    expect(wrapper.find('.legend').exists()).toBe(false)
    expect(wrapper.findAll('.bar.previous')).toHaveLength(0)
  })

  it('前の年に読了があれば、左に前の年・右に選んだ年の棒を並べ、合計と差を出す', () => {
    const previous = [3, 2, 4, 3, 4, 5, 2, 3, 2, 3, 2, 2] // 35 冊
    const wrapper = mount(StatsView, {
      props: {
        stats: { ...stats, finished_in_previous_year: 35, previous_year_by_month: previous },
        today,
      },
    })
    expect(wrapper.find('.previous-count').text()).toBe('2025年は 35 冊（＋7 冊）')
    expect(wrapper.find('.legend').text()).toBe('2025年2026年')

    const months = wrapper.findAll('.month')
    // 左が前の年（灰色）、右が選んだ年（緑）。いちばん多い 7 冊（2026 年 6 月）を 100% にする
    const june = months[5]!.findAll('.bar')
    expect(june.map((b) => b.classes().includes('previous'))).toEqual([true, false])
    expect(june.map((b) => b.attributes('style'))).toEqual(['height: 71%;', 'height: 100%;'])
    expect(months[5]!.attributes('aria-label')).toBe('6月 7冊（2025年 5冊）')
    // まだ来ていない 12 月は、前の年の棒だけ（選んだ年の棒は CSS で隠す）
    expect(months[11]!.attributes('aria-label')).toBe('12月 まだ（2025年 2冊）')
  })

  it('差が 0 なら「同じ」、減ったら「−」', () => {
    const same = mount(StatsView, {
      props: { stats: { ...stats, finished_in_previous_year: 42 }, today },
    })
    expect(same.find('.previous-count').text()).toBe('2025年は 42 冊（同じ）')
    const fewer = mount(StatsView, {
      props: { stats: { ...stats, finished_in_previous_year: 50 }, today },
    })
    expect(fewer.find('.previous-count').text()).toBe('2025年は 50 冊（−8 冊）')
  })
})
