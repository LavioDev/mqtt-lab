<script setup lang="ts">
import { computed, onMounted, onUnmounted, ref } from 'vue'

type TelemetryPoint = { received_at: string; temperature_c: number; vibration_mm_s: number }
type Message = {
  id: number
  received_at: string
  topic: string
  packet_type: 'PUBLISH'
  device_id: string | null
  qos: number
  retained: boolean
  payload: { kind: 'json' | 'text' | 'base64'; value: string; truncated: boolean }
  telemetry: TelemetryPoint | null
  timing: { sent_at_ms: number | null; received_at_ms: number; latency_ms: number | null; firmware_send_us: number | null } | null
}
type State = {
  broker: { connected: boolean; changed_at: string | null; stats_at: string | null }
  metrics: Record<string, number>
  devices: { active_count: number; active_window_seconds: number }
  iot_publish_count: number
  telemetry_rate: number
  last_message_at: string | null
  messages: Message[]
  telemetry: TelemetryPoint[]
}

const blankState = (): State => ({
  broker: { connected: false, changed_at: null, stats_at: null },
  metrics: {}, devices: { active_count: 0, active_window_seconds: 15 }, iot_publish_count: 0,
  telemetry_rate: 0, last_message_at: null, messages: [], telemetry: [],
})
const brokerId = ref<'plain' | 'tls'>('plain')
const brokerTabs = [{ id: 'plain', label: 'BROKER 1883 · PLAINTEXT' }, { id: 'tls', label: 'BROKER 8883 · TLS' }] as const
const state = ref<State>(blankState())
const browserConnected = ref(false)
const loaded = ref(false)
const autoScroll = ref(true)
const topicFilter = ref('')
const selectedMessage = ref<Message | null>(null)
type Key = 'temperature_c' | 'vibration_mm_s'
const limits = ref<Record<Key, number | null>>(JSON.parse(localStorage.getItem('limits') ?? 'null') ?? { temperature_c: null, vibration_mm_s: null })
const draft = ref<Record<Key, string>>({ temperature_c: '', vibration_mm_s: '' })
const showLimits = ref(false)
const eventSource = ref<EventSource | null>(null)
const tableBody = ref<HTMLElement | null>(null)

const filteredMessages = computed(() => {
  const filter = topicFilter.value.trim().toLowerCase()
  return filter ? state.value.messages.filter((item) => item.topic.toLowerCase().includes(filter)) : state.value.messages
})
const latestTelemetry = computed(() => state.value.telemetry.at(-1) ?? null)
const metrics = computed(() => state.value.metrics)

function applySnapshot(snapshot: State) {
  state.value = snapshot
  loaded.value = true
  scrollTable()
}

function scrollTable() {
  if (!autoScroll.value) return
  requestAnimationFrame(() => {
    if (tableBody.value) tableBody.value.scrollTop = 0
  })
}

function connectEvents() {
  const source = new EventSource(`/api/events?broker=${brokerId.value}`)
  eventSource.value = source
  source.onopen = () => { browserConnected.value = true }
  source.onerror = () => { browserConnected.value = false }
  source.addEventListener('snapshot', (event) => {
    applySnapshot(JSON.parse((event as MessageEvent).data) as State)
  })
  source.addEventListener('message', (event) => {
    const item = JSON.parse((event as MessageEvent).data) as Message
    state.value.messages = [item, ...state.value.messages].slice(0, 100)
    state.value.last_message_at = item.received_at
    if (item.telemetry) state.value.telemetry = [...state.value.telemetry, item.telemetry].slice(-120)
    scrollTable()
  })
  source.addEventListener('broker', (event) => {
    const update = JSON.parse((event as MessageEvent).data) as { connected: boolean; changed_at: string | null }
    state.value.broker = { ...state.value.broker, ...update }
  })
  source.addEventListener('metrics', (event) => {
    const update = JSON.parse((event as MessageEvent).data) as { metrics: Record<string, number>; stats_at: string }
    state.value.metrics = update.metrics
    state.value.broker.stats_at = update.stats_at
  })
  source.addEventListener('devices', (event) => {
    state.value.devices = JSON.parse((event as MessageEvent).data) as State['devices']
  })
  source.addEventListener('iot_messages', (event) => {
    state.value.iot_publish_count = (JSON.parse((event as MessageEvent).data) as { count: number }).count
  })
  source.addEventListener('rate', (event) => {
    state.value.telemetry_rate = (JSON.parse((event as MessageEvent).data) as { telemetry_rate: number }).telemetry_rate
  })
}

function selectBroker(id: 'plain' | 'tls') {
  if (id === brokerId.value) return
  eventSource.value?.close()
  brokerId.value = id
  state.value = blankState()
  selectedMessage.value = null
  loaded.value = false
  connectEvents()
}

function formatTime(value: string | null | undefined) {
  if (!value) return 'Chưa có dữ liệu'
  return new Intl.DateTimeFormat('vi-VN', { hour: '2-digit', minute: '2-digit', second: '2-digit' }).format(new Date(value))
}
function timingRows(message: Message) {
  const t = message.timing
  if (!t) return []
  const rows: [string, string][] = []
  if (t.sent_at_ms !== null) rows.push(['FIRMWARE GỬI (NTP)', new Date(t.sent_at_ms).toISOString().slice(11, 23)])
  rows.push(['DASHBOARD NHẬN', new Date(t.received_at_ms).toISOString().slice(11, 23)])
  if (t.latency_ms !== null) rows.push(['ĐỘ TRỄ FIRMWARE → DASHBOARD', `${t.latency_ms} ms${t.latency_ms < 0 ? ' (lệch đồng hồ)' : ''}`])
  if (t.firmware_send_us !== null) rows.push(['FIRMWARE: ĐÓNG GÓI + MÃ HÓA + GHI SOCKET (BẢN TIN TRƯỚC)', `${(t.firmware_send_us / 1000).toFixed(2)} ms`])
  return rows
}
function formatNumber(value: number | undefined) {
  return value === undefined ? '—' : new Intl.NumberFormat('vi-VN', { maximumFractionDigits: 1 }).format(value)
}
function formatBytes(value: number | undefined) {
  if (value === undefined) return '—'
  if (value < 1024) return `${formatNumber(value)} B`
  if (value < 1024 ** 2) return `${formatNumber(value / 1024)} KB`
  return `${formatNumber(value / 1024 ** 2)} MB`
}
function formatDuration(seconds: number | undefined) {
  if (seconds === undefined) return '—'
  const days = Math.floor(seconds / 86400)
  const hours = Math.floor((seconds % 86400) / 3600)
  const minutes = Math.floor((seconds % 3600) / 60)
  const remainder = Math.floor(seconds % 60)
  return days ? `${days} ngày ${hours} giờ` : hours ? `${hours} giờ ${minutes} phút` : `${minutes} phút ${remainder} giây`
}
function payloadPreview(message: Message) {
  const value = message.payload.kind === 'base64' ? `base64: ${message.payload.value}` : message.payload.value
  return value.length > 180 ? `${value.slice(0, 180)}…` : value
}
function payloadDetail(message: Message) {
  if (message.payload.kind !== 'json') return message.payload.value
  try { return JSON.stringify(JSON.parse(message.payload.value), null, 2) } catch { return message.payload.value }
}
function range(key: Key) {
  const values = state.value.telemetry.map((point) => point[key])
  const limit = limits.value[key]
  if (limit !== null) values.push(limit) // keep the red line inside the chart
  return { min: Math.min(...values), max: Math.max(...values) }
}
function yOf(key: Key, value: number) {
  const { min, max } = range(key)
  return 150 - ((value - min) / (max - min || 1)) * 122
}
function chartPath(key: Key) {
  const points = state.value.telemetry
  return points.map((point, index) => {
    const x = points.length === 1 ? 350 : 16 + (index / (points.length - 1)) * 668
    return `${index ? 'L' : 'M'}${x.toFixed(1)},${yOf(key, point[key]).toFixed(1)}`
  }).join(' ')
}
function chartLabels(key: Key) {
  if (!state.value.telemetry.length) return ['—', '—', '—']
  const { min, max } = range(key)
  return [max, (max + min) / 2, min].map((value) => value.toFixed(1))
}
function exceeds(message: Message) {
  const t = message.telemetry
  return !!t && ((limits.value.temperature_c !== null && t.temperature_c > limits.value.temperature_c) ||
    (limits.value.vibration_mm_s !== null && t.vibration_mm_s > limits.value.vibration_mm_s))
}
function openLimits() {
  draft.value = { temperature_c: limits.value.temperature_c?.toString() ?? '', vibration_mm_s: limits.value.vibration_mm_s?.toString() ?? '' }
  showLimits.value = true
}
function saveLimits() {
  const parse = (v: string) => (v.trim() === '' || !Number.isFinite(Number(v)) ? null : Number(v))
  limits.value = { temperature_c: parse(draft.value.temperature_c), vibration_mm_s: parse(draft.value.vibration_mm_s) }
  localStorage.setItem('limits', JSON.stringify(limits.value))
  showLimits.value = false
}
function chartLast(key: 'temperature_c' | 'vibration_mm_s') {
  if (!latestTelemetry.value) return '—'
  return formatNumber(latestTelemetry.value[key])
}

onMounted(connectEvents)
onUnmounted(() => eventSource.value?.close())
</script>

<template>
  <main id="top" class="shell">
    <header class="topbar">
      <a class="brand" href="#top" aria-label="MQTT LAB trang chủ">
        <span class="brand-mark"><i></i><i></i><i></i></span>
        <span>MQTT<span class="brand-light"> LAB</span></span>
      </a>
      <div class="header-statuses" aria-label="Trạng thái kết nối">
        <span class="status-pill" :class="browserConnected ? 'online' : 'waiting'">
          <span class="status-indicator"></span>
          <span>DASHBOARD {{ browserConnected ? 'ĐANG TRỰC TUYẾN' : 'ĐANG KẾT NỐI' }}</span>
        </span>
        <span class="status-pill" :class="state.broker.connected ? 'online' : 'offline'">
          <span class="status-indicator"></span>
          <span>MOSQUITTO {{ state.broker.connected ? 'ĐÃ KẾT NỐI' : 'MẤT KẾT NỐI' }}</span>
        </span>
      </div>
    </header>

    <div class="broker-tabs" role="tablist" aria-label="Chọn broker">
      <button v-for="tab in brokerTabs" :key="tab.id" type="button" role="tab" :class="{ active: brokerId === tab.id }"
        :aria-selected="brokerId === tab.id" @click="selectBroker(tab.id)">{{ tab.label }}</button>
    </div>

    <section class="stats-grid" aria-label="Thống kê thiết bị và broker">
      <article class="stat-card accent-cyan">
        <div class="stat-label">THIẾT BỊ ĐANG HOẠT ĐỘNG <span class="stat-symbol">◉</span></div>
        <div class="stat-value">{{ formatNumber(state.devices.active_count) }}<small> thiết bị</small></div>
        <div class="stat-foot">Có telemetry trong {{ state.devices.active_window_seconds }} giây gần nhất</div>
      </article>
      <article class="stat-card accent-violet">
        <div class="stat-label">BROKER UPTIME <span class="stat-symbol">◷</span></div>
        <div class="stat-value compact">{{ formatDuration(metrics.uptime_seconds) }}</div>
        <div class="stat-foot">Mosquitto · MQTT 3.1.1</div>
      </article>
      <article class="stat-card accent-blue">
        <div class="stat-label">IOT PUBLISH ĐÃ NHẬN <span class="stat-symbol">⇩</span></div>
        <div class="stat-value">{{ formatNumber(state.iot_publish_count) }}<small> gói tin</small></div>
      </article>
      <article class="stat-card accent-orange">
        <div class="stat-label">TELEMETRY OBSERVED <span class="stat-symbol">⌁</span></div>
        <div class="stat-value">{{ formatNumber(state.telemetry_rate) }}<small> msg/s</small></div>
        <div class="stat-foot">{{ state.last_message_at ? `Tin cuối · ${formatTime(state.last_message_at)}` : 'Đang chờ bản tin đầu tiên' }}</div>
      </article>
    </section>

    <section class="charts-grid">
      <article class="panel chart-panel">
        <div class="panel-heading">
          <div><div class="panel-kicker"><span class="legend-dot temp-dot"></span> MACHINE-01 · TEMPERATURE</div><h2>Nhiệt độ <span>°C</span></h2></div>
          <div class="chart-current">{{ chartLast('temperature_c') }}<small> °C</small></div>
        </div>
        <div class="chart-area">
          <div class="chart-y-labels"><span>{{ chartLabels('temperature_c')[0] }}</span><span>{{ chartLabels('temperature_c')[1] }}</span><span>{{ chartLabels('temperature_c')[2] }}</span></div>
          <svg viewBox="0 0 700 170" preserveAspectRatio="none" role="img" aria-label="Biểu đồ nhiệt độ theo thời gian">
            <defs><linearGradient id="tempFill" x1="0" x2="0" y1="0" y2="1"><stop offset="0%" stop-color="var(--teal)" stop-opacity=".18"/><stop offset="100%" stop-color="var(--teal)" stop-opacity="0"/></linearGradient></defs>
            <path class="grid-line" d="M0 28H700 M0 89H700 M0 150H700"/>
            <line v-if="limits.temperature_c !== null && state.telemetry.length" class="limit-line" x1="0" x2="700" :y1="yOf('temperature_c', limits.temperature_c)" :y2="yOf('temperature_c', limits.temperature_c)"/>
            <path v-if="state.telemetry.length > 1" :d="`${chartPath('temperature_c')} L684,150 L16,150 Z`" fill="url(#tempFill)"/>
            <path v-if="state.telemetry.length > 1" class="chart-line temp-line" :d="chartPath('temperature_c')"/>
            <text v-if="!state.telemetry.length" x="350" y="92" text-anchor="middle" class="empty-chart">Đang chờ telemetry từ ESP32</text>
            <circle v-if="latestTelemetry && state.telemetry.length > 1" cx="684" :cy="yOf('temperature_c', latestTelemetry.temperature_c)" r="4" class="chart-point temp-point"/>
          </svg>
        </div>
        <div class="chart-axis"><span>{{ state.telemetry.length ? formatTime(state.telemetry[0].received_at) : '—' }}</span><span>{{ state.telemetry.length }} điểm · {{ formatTime(latestTelemetry?.received_at) }}</span></div>
      </article>
      <article class="panel chart-panel">
        <div class="panel-heading">
          <div><div class="panel-kicker"><span class="legend-dot vibration-dot"></span> MACHINE-01 · VIBRATION</div><h2>Rung động <span>mm/s</span></h2></div>
          <div class="chart-current violet-text">{{ chartLast('vibration_mm_s') }}<small> mm/s</small></div>
        </div>
        <div class="chart-area">
          <div class="chart-y-labels"><span>{{ chartLabels('vibration_mm_s')[0] }}</span><span>{{ chartLabels('vibration_mm_s')[1] }}</span><span>{{ chartLabels('vibration_mm_s')[2] }}</span></div>
          <svg viewBox="0 0 700 170" preserveAspectRatio="none" role="img" aria-label="Biểu đồ rung động theo thời gian">
            <defs><linearGradient id="vibFill" x1="0" x2="0" y1="0" y2="1"><stop offset="0%" stop-color="var(--violet)" stop-opacity=".18"/><stop offset="100%" stop-color="var(--violet)" stop-opacity="0"/></linearGradient></defs>
            <path class="grid-line" d="M0 28H700 M0 89H700 M0 150H700"/>
            <line v-if="limits.vibration_mm_s !== null && state.telemetry.length" class="limit-line" x1="0" x2="700" :y1="yOf('vibration_mm_s', limits.vibration_mm_s)" :y2="yOf('vibration_mm_s', limits.vibration_mm_s)"/>
            <path v-if="state.telemetry.length > 1" :d="`${chartPath('vibration_mm_s')} L684,150 L16,150 Z`" fill="url(#vibFill)"/>
            <path v-if="state.telemetry.length > 1" class="chart-line vib-line" :d="chartPath('vibration_mm_s')"/>
            <text v-if="!state.telemetry.length" x="350" y="92" text-anchor="middle" class="empty-chart">Đang chờ telemetry từ ESP32</text>
            <circle v-if="latestTelemetry && state.telemetry.length > 1" cx="684" :cy="yOf('vibration_mm_s', latestTelemetry.vibration_mm_s)" r="4" class="chart-point vib-point"/>
          </svg>
        </div>
        <div class="chart-axis"><span>{{ state.telemetry.length ? formatTime(state.telemetry[0].received_at) : '—' }}</span><span>{{ state.telemetry.length }} điểm · {{ formatTime(latestTelemetry?.received_at) }}</span></div>
      </article>
    </section>

    <section class="panel traffic-panel">
      <div class="traffic-heading">
        <div>
          <div class="panel-kicker"><span class="legend-dot temp-dot"></span> MQTT PUBLISH · factory/#</div>
          <h2>Dòng bản tin <span class="count-badge">{{ filteredMessages.length }} PUBLISH</span></h2>
        </div>
        <div class="traffic-controls">
          <label class="filter-box"><span>⌕</span><input v-model="topicFilter" type="search" placeholder="Lọc theo topic…" aria-label="Lọc bản tin theo topic" /></label>
          <button type="button" class="limit-button" @click="openLimits">⚠ Đặt ngưỡng</button>
          <label class="scroll-toggle"><input v-model="autoScroll" type="checkbox"/><span class="toggle-track"></span><span>Tự cuộn</span></label>
        </div>
      </div>
      <div class="table-wrap" ref="tableBody">
        <table>
          <thead><tr><th>THỜI GIAN</th><th>LOẠI GÓI</th><th>TOPIC</th><th>QOS</th><th>RETAINED</th><th>PAYLOAD</th><th></th></tr></thead>
          <tbody v-if="filteredMessages.length">
            <tr v-for="message in filteredMessages" :key="message.id" :class="{ over: exceeds(message) }" @click="selectedMessage = message" tabindex="0" @keydown.enter="selectedMessage = message">
              <td class="time-cell">{{ formatTime(message.received_at) }}</td>
              <td><span class="packet-chip">{{ message.packet_type }}</span></td>
              <td><code class="topic-chip">{{ message.topic }}</code></td>
              <td><span class="qos-chip">{{ message.qos }}</span></td>
              <td><span class="retained" :class="message.retained ? 'yes' : ''">{{ message.retained ? 'YES' : 'NO' }}</span></td>
              <td><code class="payload-preview">{{ payloadPreview(message) }}<span v-if="message.payload.truncated" class="truncated-mark"> · đã cắt</span></code></td>
              <td class="open-cell">↗</td>
            </tr>
          </tbody>
        </table>
        <div v-if="!filteredMessages.length" class="empty-state">
          <div class="empty-icon">⌁</div>
          <strong>{{ loaded ? 'Chưa có bản tin phù hợp' : 'Đang kết nối tới broker' }}</strong>
          <span>{{ loaded ? 'Khi ESP32 publish dữ liệu, bản tin sẽ xuất hiện tại đây.' : 'Dashboard sẽ tự cập nhật khi kết nối thành công.' }}</span>
        </div>
      </div>
      <div class="table-footer"><span><i class="live-dot"></i> MQTT PUBLISH STREAM</span><span>Nhận gần nhất · {{ formatTime(state.last_message_at) }}</span></div>
    </section>

    <footer><span>MQTT LAB <b>·</b> LIVE MONITOR</span><span>Broker statistics refresh theo chu kỳ Mosquitto</span></footer>

    <div v-if="showLimits" class="modal-backdrop" @click.self="showLimits = false" @keydown.esc="showLimits = false">
      <form class="detail-modal limit-modal" role="dialog" aria-modal="true" aria-label="Đặt ngưỡng cảnh báo" @submit.prevent="saveLimits">
        <div class="modal-head"><div><div class="panel-kicker">CẢNH BÁO</div><h2>Đặt ngưỡng</h2></div><button type="button" class="close-button" @click="showLimits = false" aria-label="Đóng">×</button></div>
        <label>Nhiệt độ tối đa (°C)<input v-model="draft.temperature_c" type="number" step="any" placeholder="Để trống = tắt" autofocus /></label>
        <label>Rung động tối đa (mm/s)<input v-model="draft.vibration_mm_s" type="number" step="any" placeholder="Để trống = tắt" /></label>
        <button type="submit" class="limit-button">Lưu</button>
      </form>
    </div>

    <div v-if="selectedMessage" class="modal-backdrop" @click.self="selectedMessage = null" @keydown.esc="selectedMessage = null">
      <section class="detail-modal" role="dialog" aria-modal="true" aria-label="Chi tiết bản tin">
        <div class="modal-head"><div><div class="panel-kicker">MQTT PUBLISH · #{{ selectedMessage.id }}</div><h2>Chi tiết bản tin</h2></div><button class="close-button" @click="selectedMessage = null" aria-label="Đóng">×</button></div>
        <div class="detail-meta"><span>MQTT PACKET</span><code>{{ selectedMessage.packet_type }}</code><span>DEVICE ID</span><code>{{ selectedMessage.device_id || 'Không có trong payload' }}</code><span>TOPIC</span><code>{{ selectedMessage.topic }}</code><span>THỜI GIAN NHẬN</span><code>{{ formatTime(selectedMessage.received_at) }}</code><span>QOS / RETAINED</span><code>{{ selectedMessage.qos }} / {{ selectedMessage.retained ? 'yes' : 'no' }}</code><span>PAYLOAD TYPE</span><code>{{ selectedMessage.payload.kind }}{{ selectedMessage.payload.truncated ? ' · truncated at 64 KiB' : '' }}</code></div>
        <div v-if="timingRows(selectedMessage).length" class="detail-meta"><template v-for="[label, value] in timingRows(selectedMessage)" :key="label"><span>{{ label }}</span><code>{{ value }}</code></template></div>
        <p v-if="timingRows(selectedMessage).length" class="timing-note">Độ trễ = giờ dashboard nhận − giờ firmware gửi (đồng hồ ESP32 qua NTP so với đồng hồ máy chạy Docker), gồm mạng, mã hóa/giải mã TLS, broker và dashboard; không tách riêng từng bước được.</p>
        <pre class="detail-payload">{{ payloadDetail(selectedMessage) }}</pre>
      </section>
    </div>
  </main>
</template>
