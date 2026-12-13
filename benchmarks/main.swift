import Foundation
let codes = HintCode.make(count: 350, alphabet: "asdfghjklqwertyuiopzxcvbnm")
let template = HintInput(codes: codes)
var times: [Double] = []
var checksum = 0
for _ in 0..<5 {
    let t = ProcessInfo.processInfo.systemUptime
    for _ in 0..<50 {
        for code in codes {
            var input = template
            for key in code {
                if case .selected(let i) = input.append(key) { checksum += i }
            }
        }
    }
    times.append(ProcessInfo.processInfo.systemUptime - t)
}
print(String(format: "median %.6f s; checksum %d; 17,500 selections/run", times.sorted()[2], checksum))
