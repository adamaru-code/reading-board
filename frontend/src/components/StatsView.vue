<script setup lang="ts">
import { computed } from 'vue'
import type { BookStats } from '../types/book'
import FinishedMonthlyChart from './FinishedMonthlyChart.vue'
import FinishedGenreChart from './FinishedGenreChart.vue'
import FinishedAuthorChart from './FinishedAuthorChart.vue'

// 統計（/stats）：読了冊数（今年・今月・これまで）と、選んだ年の月ごと・ジャンル別の読了冊数のグラフ。
// 値は親（KanbanBoard.vue）が GET /api/books/stats で取って渡す。年を選ぶと change-year で親に伝え、親が取り直す。
// 絞り込みには連動しない
const props = withDefaults(
  defineProps<{
    stats: BookStats | null
    failed?: boolean // 取得に失敗した
    today?: Date // 今年・今月（テストで日付を決めるため。ふだんは今日）
  }>(),
  { failed: false, today: () => new Date() },
)
const emit = defineEmits<{ 'change-year': [year: number] }>()

// 今年を選んでいるときだけ今月を渡す（まだ来ていない月を線だけにし、今月を強調する）
const currentMonth = computed(() =>
  props.stats?.year === props.today.getFullYear() ? props.today.getMonth() + 1 : undefined,
)

// 前の年に読了があれば比べる（無ければ今までどおりの見た目。#378）
const comparing = computed(() => (props.stats?.finished_in_previous_year ?? 0) > 0)
// 「（＋8 冊）」「（−3 冊）」「（同じ）」
const difference = computed(() => {
  if (!props.stats) return ''
  const diff = props.stats.finished_in_year - props.stats.finished_in_previous_year
  if (diff === 0) return '同じ'
  return `${diff > 0 ? '＋' : '−'}${Math.abs(diff)} 冊`
})

function onYearChange(event: Event) {
  emit('change-year', Number((event.target as HTMLSelectElement).value))
}
</script>

<template>
  <main class="stats-page">
    <h2 class="visually-hidden">統計</h2>
    <p v-if="failed" class="stats-state" role="alert">
      統計を取得できませんでした。時間をおいて再度お試しください。
    </p>
    <p v-else-if="!stats" class="stats-state">読み込み中…</p>
    <template v-else>
      <dl class="tiles">
        <div class="tile">
          <dt>今年の読了</dt>
          <dd>{{ stats.finished_this_year }} <small>冊</small></dd>
        </div>
        <div class="tile">
          <dt>今月の読了</dt>
          <dd>{{ stats.finished_this_month }} <small>冊</small></dd>
        </div>
        <div class="tile">
          <dt>これまでの読了</dt>
          <dd>{{ stats.finished_total }} <small>冊</small></dd>
        </div>
      </dl>
      <div class="year-bar">
        <label class="year-select">
          表示する年
          <select :value="stats.year" @change="onYearChange">
            <option v-for="y in stats.years" :key="y" :value="y">{{ y }}年</option>
          </select>
        </label>
        <span class="year-count">{{ stats.year }}年の読了 {{ stats.finished_in_year }} 冊</span>
        <span v-if="comparing" class="previous-count">
          {{ stats.year - 1 }}年は {{ stats.finished_in_previous_year }} 冊（<b>{{ difference }}</b
          >）
        </span>
      </div>
      <FinishedMonthlyChart
        :counts="stats.finished_by_month"
        :year="stats.year"
        :current-month="currentMonth"
        :previous-counts="comparing ? stats.previous_year_by_month : undefined"
      />
      <FinishedGenreChart :counts="stats.finished_by_genre" :year="stats.year" />
      <FinishedAuthorChart :authors="stats.top_authors" :year="stats.year" />
    </template>
  </main>
</template>

<style scoped>
.stats-page {
  margin: 24px;
  max-width: 880px;
}
.stats-state {
  color: var(--text-sub);
}
.tiles {
  display: flex;
  flex-wrap: wrap;
  gap: 12px;
  margin: 0 0 14px;
}
.tile {
  background: var(--surface);
  border-radius: 8px;
  padding: 12px 16px;
  min-width: 120px;
  box-shadow: 0 1px 1px rgba(9, 30, 66, 0.12);
}
.tile dt {
  font-size: 12px;
  color: var(--text-sub);
}
.tile dd {
  margin: 2px 0 0;
  font-size: 26px;
  font-weight: 700;
  font-variant-numeric: tabular-nums;
}
.tile small {
  font-size: 13px;
  font-weight: 600;
  color: var(--text-sub);
}
.year-bar {
  display: flex;
  align-items: center;
  flex-wrap: wrap;
  gap: 8px 16px;
  margin: 0 0 10px;
}
.year-select {
  display: flex;
  align-items: center;
  gap: 6px;
  font-size: 13px;
  color: var(--text-sub);
}
.year-select select {
  padding: 5px 8px;
  border: 1px solid var(--border-input);
  border-radius: 6px;
  font: inherit;
  color: var(--text);
}
.year-count {
  font-size: 13px;
  font-weight: 600;
}
.previous-count {
  font-size: 13px;
  color: var(--text-sub);
}
.previous-count b {
  color: var(--text);
}
</style>
