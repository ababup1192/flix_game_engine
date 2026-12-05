// Package expr は cdp.Capture が頁で評価する式の字。cdp と cdptest が同じ字を見るための葉（import 0）。
//
// WhyNot: cdp の中に置かないのは、cdptest が cdp を import すると cdp の内部テストが cdptest を import できず循環するため。
package expr

// ReadyProbe は頁の合図（window.fgeCaptureReady・fgeCaptureError）を 1 度に読む式。
const ReadyProbe = `(() => ({
  ready: window.fgeCaptureReady === true,
  error: typeof window.fgeCaptureError === "string" ? window.fgeCaptureError : "",
  state: document.readyState
}))()`

// CaptureExpr は頁の window.fgeCapture() の値を受け取る式。
const CaptureExpr = `(typeof window.fgeCapture === "function") ? window.fgeCapture() : null`
