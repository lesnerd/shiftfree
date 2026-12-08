import Foundation
import PDFKit
let document = PDFDocument(url: URL(fileURLWithPath: CommandLine.arguments[1]))!
for i in 0..<document.pageCount { print(document.page(at:i)!.string ?? "") }
