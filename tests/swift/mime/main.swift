// Compiled together with swift/Sources/AppleBridge/MimeMessage.swift by
// tests/swift-mime.test.ts. Synthetic messages only.
import Foundation

func check(_ ok: Bool, _ msg: String) {
    print(ok ? "ok  " : "FAIL", msg)
    if !ok { exit(1) }
}

let gif = "R0lGODlhAQABAIAAAP///wAAACH5BAEAAAAALAAAAAABAAEAAAICRAEAOw=="
let source = """
From: Shop <shop@example.invalid>\r
Subject: Receipt\r
Content-Type: multipart/related;\r
 boundary="outer"\r
\r
preamble\r
--outer\r
Content-Type: multipart/alternative; boundary=inner\r
\r
--inner\r
Content-Type: text/plain; charset=utf-8\r
\r
plain fallback\r
--inner\r
Content-Type: text/html; charset=iso-8859-1\r
Content-Transfer-Encoding: quoted-printable\r
\r
<html><body><p>Gr=FC=DFe, Total CHF 5.90</p><img src=3D"cid:logo@x"><p>long=\r
 line</p></body></html>\r
--inner--\r
--outer\r
Content-Type: image/gif\r
Content-ID: <logo@x>\r
Content-Transfer-Encoding: base64\r
\r
\(gif)\r
--outer\r
Content-Type: application/pdf\r
Content-Disposition: attachment; filename="x.pdf"\r
\r
%PDF-not-really\r
--outer--\r

"""

let msg = MimePart(source: Data(source.utf8))
check(msg.mediaType == "multipart/related", "folded content type: \(msg.mediaType)")
check(msg.parameter("boundary") == "outer", "quoted boundary")
check(msg.leaves.count == 4, "four leaves: \(msg.leaves.count)")
let html = msg.renderableHTML()
check(html.contains("Grüße, Total CHF 5.90"), "quoted-printable in iso-8859-1 decoded")
check(html.contains("long line"), "soft line break removed")
check(html.contains("src=\"data:image/gif;base64,\(gif)\""), "cid image inlined")
check(!html.contains("cid:"), "no cid left")
check(!html.contains("plain fallback"), "html preferred over plain")

let plain = MimePart(source: Data("Subject: x\n\n<b>Hi</b> & bye".utf8))
check(plain.renderableHTML().contains("&lt;b&gt;Hi&lt;/b&gt; &amp; bye"), "plain text escaped")

let b64 = MimePart(source: Data("Content-Type: text/html; charset=utf-8\nContent-Transfer-Encoding: base64\n\nPGI+w6Q8L2I+\n".utf8))
check(b64.renderableHTML() == "<b>ä</b>", "base64 html: \(b64.renderableHTML())")
