import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Ui

Panel {
  id: root
  moduleName: "pumbah.MarketWatch"
  ipcTarget: "pumbah.MarketWatch"

  property var symbols: []
  property int selectedIndex: 0
  property var quote: ({})
  property var candles: []
  property var quoteMap: ({})
  property var candleMap: ({})
  property int fetchQueueIndex: 0
  property string fetchSymbol: ""
  property int marqueeOffset: 0
  property string errorText: ""
  property bool loading: false
  property int dataVersion: 0
  property string draftSymbols: ""
  property string draftApiKey: ""
  property string selectedTimeframe: "15m"

  readonly property string barIcon: "↗"
  readonly property color fg: root.bar ? root.bar.foreground : Color.foreground
  readonly property color dim: Qt.darker(fg, 1.45)
  readonly property string selectedSymbol: symbols.length > 0 ? symbols[Math.min(selectedIndex, symbols.length - 1)] : "AAPL"
  readonly property bool priceUp: Number(quote.change || 0) >= 0
  readonly property color accent: priceUp ? "#8bd5a1" : "#ed8796"
  readonly property string tickerText: buildTickerText()
  readonly property string marqueeText: {
    var source = tickerText + "     " + tickerText
    if (source.length === 0) return "MARKETS"
    var start = marqueeOffset % Math.max(1, tickerText.length + 5)
    return source.slice(start, start + 24)
  }
  readonly property var timeframeValues: ["1m", "5m", "15m", "30m", "60m", "90m", "1d", "1wk"]
  readonly property var timeframeLabels: ["1 minuto", "5 minuti", "15 minuti", "30 minuti", "1 ora", "90 minuti", "1 giorno", "1 settimana"]
  readonly property int refreshSeconds: {
    var v = settings ? settings.refreshSeconds : undefined
    return typeof v === "number" && v >= 30 ? v : 60
  }

  function settingString(name, fallback) {
    var v = settings ? settings[name] : undefined
    return typeof v === "string" && v.length > 0 ? v : fallback
  }

  function parseSymbolList(rawText) {
    var raw = String(rawText || "").split(",")
    var result = []
    for (var i = 0; i < raw.length; i++) {
      var value = raw[i].trim()
      if (value.length > 0 && result.indexOf(value) < 0) result.push(value)
    }
    return result.length > 0 ? result : ["AAPL"]
  }

  function buildTickerText() {
    if (!symbols || symbols.length === 0) return "MARKETS"
    var parts = []
    for (var i = 0; i < symbols.length; i++) {
      var symbol = symbols[i]
      var item = quoteMap[symbol]
      var value = item ? formatPrice(item.price) : "—"
      var change = item ? ((item.changePct >= 0 ? "+" : "") + Number(item.changePct || 0).toFixed(2) + "%") : ""
      parts.push(symbol + " " + value + (change ? " " + change : ""))
    }
    return parts.join("   •   ")
  }

  function reloadSymbols() {
    symbols = parseSymbolList(settingString("symbols", "AAPL,MSFT,EURUSD=X,GBPUSD=X"))
    if (selectedIndex >= symbols.length) selectedIndex = 0
  }

  function syncDraftFields() {
    draftSymbols = settingString("symbols", "AAPL,MSFT,EURUSD=X,GBPUSD=X")
    draftApiKey = settingString("apiKey", "")
    var value = settingString("timeframe", "15m")
    selectedTimeframe = timeframeValues.indexOf(value) >= 0 ? value : "15m"
  }

  function historyRange(interval) {
    if (interval === "1m") return "1d"
    if (["2m", "5m", "15m", "30m", "90m"].indexOf(interval) >= 0) return "5d"
    if (interval === "60m") return "1mo"
    if (interval === "1d") return "6mo"
    if (interval === "1wk") return "2y"
    return "1d"
  }

  function savePanelSettings() {
    if (!root.bar || !root.bar.shell || typeof root.bar.shell.updateEntryInline !== "function") {
      errorText = "Impossibile salvare le impostazioni nella shell"
      return
    }
    var next = {}
    if (settings) {
      for (var key in settings) {
        if (key !== "id") next[key] = settings[key]
      }
    }
    next.symbols = String(symbolField.text || "AAPL")
    next.timeframe = root.selectedTimeframe
    next.apiKeySource = "inline"
    next.apiKey = String(keyField.text || "")
    root.bar.shell.updateEntryInline(root.moduleName, next)
    draftSymbols = next.symbols
    draftApiKey = next.apiKey
    symbols = parseSymbolList(next.symbols)
    selectedIndex = 0
    fetchData()
  }

  function selectSymbol(symbol) {
    var index = symbols.indexOf(symbol)
    if (index < 0) return
    selectedIndex = index
    quote = quoteMap[symbol] || ({})
    candles = candleMap[symbol] || []
    chart.requestPaint()
  }

  function fetchData() {
    if (symbols.length === 0) reloadSymbols()
    if (fetchProc.running) return
    fetchQueueIndex = 0
    quoteMap = ({})
    candleMap = ({})
    loading = true
    errorText = ""
    fetchNextSymbol()
  }

  function fetchNextSymbol() {
    if (fetchQueueIndex >= symbols.length) {
      loading = false
      quote = quoteMap[selectedSymbol] || ({})
      candles = candleMap[selectedSymbol] || []
      chart.requestPaint()
      return
    }
    fetchSymbol = symbols[fetchQueueIndex]
    var interval = root.selectedTimeframe || settingString("timeframe", "15m")
    if (timeframeValues.indexOf(interval) < 0) interval = "15m"
    root.selectedTimeframe = interval
    var history = historyRange(interval)
    var endpoint = settingString("endpointTemplate", "https://query1.finance.yahoo.com/v8/finance/chart/{symbol}?interval={interval}&range={range}&includePrePost=false&events=div%2Csplits")
    endpoint = endpoint.replace(/\{interval\}/g, interval).replace(/\{range\}/g, history)
    var source = settingString("apiKeySource", "none").toLowerCase()
    if (["none", "inline", "file", "env"].indexOf(source) < 0) source = "none"
    fetchProc.command = ["bash", Qt.resolvedUrl("fetch.sh").toString().replace("file://", ""), fetchSymbol, endpoint, source,
                         settingString("apiKey", ""), settingString("apiKeyFile", ""), settingString("apiKeyEnv", "YAHOO_FINANCE_API_KEY"), interval, history]
    fetchProc.running = true
  }

  function parseData(raw) {
    try {
      var parsed = JSON.parse(raw)
      var result = parsed.chart && parsed.chart.result ? parsed.chart.result[0] : null
      if (!result) throw new Error("Yahoo ha restituito una risposta vuota")
      var meta = result.meta || {}
      var timestamps = result.timestamp || []
      var values = result.indicators && result.indicators.quote ? result.indicators.quote[0] : {}
      var list = []
      for (var i = 0; i < timestamps.length; i++) {
        if (values.close && values.close[i] !== null && values.close[i] !== undefined) {
          list.push({
            time: timestamps[i],
            open: Number(values.open[i]), high: Number(values.high[i]),
            low: Number(values.low[i]), close: Number(values.close[i])
          })
        }
      }
      if (list.length === 0) throw new Error("Nessun dato intraday disponibile")
      var recentCandles = list.slice(Math.max(0, list.length - 32))
      var last = recentCandles[recentCandles.length - 1].close
      var previous = recentCandles.length > 1 ? recentCandles[recentCandles.length - 2].close : last
      var currentQuote = { price: last, change: last - previous, changePct: previous ? ((last - previous) / previous) * 100 : 0, currency: meta.currency || "" }
      var nextQuotes = {}
      var nextCandles = {}
      for (var symbol in quoteMap) nextQuotes[symbol] = quoteMap[symbol]
      for (var candleSymbol in candleMap) nextCandles[candleSymbol] = candleMap[candleSymbol]
      nextQuotes[fetchSymbol] = currentQuote
      nextCandles[fetchSymbol] = recentCandles
      quoteMap = nextQuotes
      candleMap = nextCandles
      if (fetchSymbol === selectedSymbol) {
        quote = currentQuote
        candles = recentCandles
      }
      dataVersion++
      chart.requestPaint()
    } catch (e) {
      quote = ({})
      candles = []
      errorText = String(e)
    }
  }

  function formatPrice(value) {
    if (value === undefined || value === null || isNaN(value)) return "—"
    var decimals = value >= 100 ? 2 : value >= 1 ? 4 : 5
    return Number(value).toFixed(decimals)
  }

  function formatTime(epoch) {
    var date = new Date(Number(epoch) * 1000)
    return Qt.formatTime(date, "HH:mm")
  }

  function togglePanel(button) {
    if (button === Qt.MiddleButton) { fetchData(); return }
    if (opened) close()
    else { open(); fetchData() }
  }

  onOpenedChanged: {
    if (opened) { refreshTimer.start(); fetchData() }
    else refreshTimer.stop()
  }
  onSettingsChanged: { syncDraftFields(); reloadSymbols(); fetchData() }
  Component.onCompleted: { syncDraftFields(); reloadSymbols(); fetchData() }

  Process {
    id: fetchProc
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.parseData(text)
    }
    stderr: StdioCollector { waitForEnd: true }
    onExited: function(code, status) {
      if (code !== 0 && root.errorText.length === 0) root.errorText = "Alcuni dati non sono disponibili"
      root.fetchQueueIndex++
      Qt.callLater(root.fetchNextSymbol)
    }
  }

  Timer {
    id: refreshTimer
    interval: root.refreshSeconds * 1000
    repeat: true
    onTriggered: root.fetchData()
  }

  Timer {
    id: marqueeTimer
    interval: 450
    running: true
    repeat: true
    onTriggered: root.marqueeOffset++
  }

  WidgetButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: root.marqueeText
    fixedWidth: root.bar && root.bar.vertical ? -1 : Style.space(180)
    tooltipText: "Apri Market Watch"
    onPressed: function(b) { root.togglePanel(b) }
  }

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  KeyboardPanel {
    id: panel
    anchorItem: button
    owner: root
    bar: root.bar
    open: root.opened
    contentWidth: panel.fittedContentWidth(Style.space(720))
    contentHeight: panel.fittedContentHeight(contentColumn.implicitHeight)

    PanelKeyCatcher {
      id: keyCatcher
      anchors.fill: parent
      onCloseRequested: root.close()
    }

    ColumnLayout {
      id: contentColumn
      anchors.fill: parent
      anchors.margins: Style.space(16)
      spacing: Style.space(10)

      RowLayout {
        Layout.fillWidth: true
        Rectangle {
          width: 34; height: 34; radius: 10
          color: Qt.rgba(root.accent.r, root.accent.g, root.accent.b, 0.14)
          Text { anchors.centerIn: parent; text: root.barIcon; color: root.accent; font.pixelSize: 18 }
        }
        ColumnLayout {
          spacing: 0
          Text { text: "Market Watch"; color: root.fg; font.bold: true; font.pixelSize: 17 }
          Text { text: "Yahoo Finance · intraday"; color: root.dim; font.pixelSize: 11 }
        }
        Item { Layout.fillWidth: true }
        Rectangle {
          implicitWidth: statusLabel.implicitWidth + 18; height: 26; radius: 13
          color: Qt.rgba(root.accent.r, root.accent.g, root.accent.b, 0.12)
          Row {
            anchors.centerIn: parent; spacing: 6
            Rectangle { width: 6; height: 6; radius: 3; color: root.loading ? "#eed49f" : root.accent; anchors.verticalCenter: parent.verticalCenter }
            Text { id: statusLabel; text: root.loading ? "Sync" : root.selectedTimeframe; color: root.loading ? "#eed49f" : root.accent; font.pixelSize: 11; font.bold: true }
          }
        }
      }

      Text {
        text: "WATCHLIST E DATI"
        color: root.fg
        font.bold: true
        font.pixelSize: 10
        opacity: 0.7
      }

      RowLayout {
        Layout.fillWidth: true
        spacing: Style.space(8)
        TextField {
          id: symbolField
          Layout.fillWidth: true
          text: root.draftSymbols
          placeholderText: "AAPL, MSFT, EURUSD=X"
          foreground: root.fg
          font.pixelSize: 14
          Keys.onEscapePressed: keyCatcher.forceActiveFocus()
        }
        ComboBox {
          id: timeframeBox
          Layout.preferredWidth: Style.space(140)
          model: root.timeframeLabels
          currentIndex: Math.max(0, root.timeframeValues.indexOf(root.selectedTimeframe))
          onActivated: root.selectedTimeframe = root.timeframeValues[currentIndex]
        }
      }

      RowLayout {
        Layout.fillWidth: true
        TextField {
          id: keyField
          Layout.fillWidth: true
          text: root.draftApiKey
          placeholderText: "API key opzionale — incolla qui"
          echoMode: TextInput.Password
          foreground: root.fg
          font.pixelSize: 14
          Keys.onEscapePressed: keyCatcher.forceActiveFocus()
        }
        Button {
          text: "Salva impostazioni"
          onClicked: root.savePanelSettings()
        }
      }

      Rectangle {
        Layout.fillWidth: true
        Layout.preferredHeight: 78
        color: Qt.darker(Color.background, 1.05)
        radius: 12
        border.color: Qt.rgba(root.fg.r, root.fg.g, root.fg.b, 0.13)
        Flickable {
          id: tickerFlickable
          anchors.fill: parent
          anchors.margins: Style.space(8)
          clip: true
          contentWidth: tickerRow.width
          contentHeight: tickerRow.height
          boundsBehavior: Flickable.StopAtBounds
          Row {
            id: tickerRow
            spacing: Style.space(8)
            Repeater {
              model: root.symbols
              delegate: Rectangle {
                required property string modelData
                width: 132
                height: 60
                radius: 9
                color: modelData === root.selectedSymbol
                       ? Qt.rgba(root.accent.r, root.accent.g, root.accent.b, 0.14)
                       : Qt.rgba(root.fg.r, root.fg.g, root.fg.b, 0.045)
                border.width: modelData === root.selectedSymbol ? 1.5 : 1
                border.color: modelData === root.selectedSymbol
                              ? Qt.rgba(root.accent.r, root.accent.g, root.accent.b, 0.75)
                              : Qt.rgba(root.fg.r, root.fg.g, root.fg.b, 0.10)
                Column {
                  anchors.left: parent.left; anchors.right: parent.right
                  anchors.verticalCenter: parent.verticalCenter
                  anchors.leftMargin: 10; anchors.rightMargin: 10
                  spacing: 3
                  Text { text: modelData; color: root.fg; font.bold: true; font.pixelSize: 12; elide: Text.ElideRight; width: parent.width }
                  Row {
                    width: parent.width
                    Text { text: root.quoteMap[modelData] ? root.formatPrice(root.quoteMap[modelData].price) : "—"; color: root.fg; font.bold: true; font.pixelSize: 14 }
                    Item { width: 6; height: 1 }
                    Text {
                      text: root.quoteMap[modelData] ? ((root.quoteMap[modelData].changePct >= 0 ? "+" : "") + Number(root.quoteMap[modelData].changePct || 0).toFixed(2) + "%") : ""
                      color: root.quoteMap[modelData] && root.quoteMap[modelData].change >= 0 ? "#8bd5a1" : "#ed8796"
                      font.pixelSize: 10
                      anchors.verticalCenter: parent.verticalCenter
                    }
                  }
                }
                MouseArea {
                  anchors.fill: parent
                  cursorShape: Qt.PointingHandCursor
                  onClicked: root.selectSymbol(modelData)
                }
              }
            }
          }
        }
      }

      Rectangle {
        Layout.fillWidth: true
        Layout.preferredHeight: Style.space(320)
        color: Qt.darker(Color.background, 1.12)
        radius: 12
        border.color: Qt.rgba(root.fg.r, root.fg.g, root.fg.b, 0.13)
        Canvas {
          id: chart
          anchors.fill: parent
          anchors.margins: Style.space(12)
          onPaint: {
            var ctx = getContext("2d")
            ctx.reset()
            var data = root.candles
            if (!data || data.length < 2) return
            var min = data[0].low, max = data[0].high
            for (var i = 1; i < data.length; i++) { min = Math.min(min, data[i].low); max = Math.max(max, data[i].high) }
            var pad = (max - min) * 0.08 || 1
            min -= pad; max += pad
            function y(v) { return height - ((v - min) / (max - min)) * height }
            var step = width / data.length
            ctx.strokeStyle = Qt.rgba(root.fg.r, root.fg.g, root.fg.b, 0.08)
            ctx.lineWidth = 1
            for (var grid = 1; grid < 4; grid++) {
              var gy = height * grid / 4
              ctx.beginPath(); ctx.moveTo(0, gy); ctx.lineTo(width, gy); ctx.stroke()
            }
            ctx.strokeStyle = Qt.rgba(root.accent.r, root.accent.g, root.accent.b, 0.36)
            ctx.lineWidth = 1.5
            ctx.beginPath()
            for (var line = 0; line < data.length; line++) {
              var lx = step * line + step / 2
              if (line === 0) ctx.moveTo(lx, y(data[line].close))
              else ctx.lineTo(lx, y(data[line].close))
            }
            ctx.stroke()
            for (var j = 0; j < data.length; j++) {
              var c = data[j], x = step * j + step / 2
              var up = c.close >= c.open
              ctx.strokeStyle = up ? "#8bd5a1" : "#ed8796"
              ctx.fillStyle = ctx.strokeStyle
              ctx.lineWidth = 1
              ctx.beginPath(); ctx.moveTo(x, y(c.high)); ctx.lineTo(x, y(c.low)); ctx.stroke()
              var top = y(Math.max(c.open, c.close)), bottom = y(Math.min(c.open, c.close))
              ctx.fillRect(x - Math.max(2, step * 0.28), top, Math.max(4, step * 0.56), Math.max(1, bottom - top))
            }
          }
        }
      }

      RowLayout {
        Layout.fillWidth: true
        Text { text: root.candles.length > 0 ? root.formatTime(root.candles[0].time) : "—"; color: root.dim; font.pixelSize: 11 }
        Item { Layout.fillWidth: true }
        Text { text: root.candles.length > 0 ? root.formatTime(root.candles[root.candles.length - 1].time) : "—"; color: root.dim; font.pixelSize: 11 }
      }

      Text {
        Layout.fillWidth: true
        text: root.errorText.length > 0 ? root.errorText : "Yahoo Finance · dati indicativi, possibili ritardi"
        color: root.errorText.length > 0 ? "#ed8796" : root.dim
        wrapMode: Text.Wrap
        font.pixelSize: 11
      }
    }
  }
}
