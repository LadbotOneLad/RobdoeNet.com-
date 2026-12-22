use std::env, std::fs::OpenOptions, std::io::{BufRead, BufReader, Write};
fn main() {
    let args: Vec<String> = env::args().collect();
    if args.len() < 3 { return; }
    let (path, root) = (&args[1], &args[2]);
    let mut prev = "0".repeat(64);
    if let Ok(f) = std::fs::File::open(path) {
        if let Some(Ok(last)) = BufReader::new(f).lines().last() {
            if let Some(i) = last.find("\"rootSha256\":\"") {
                let s = &last[i + 14..];
                if let Some(e) = s.find('"') { prev = s[..e].to_string(); }
            }
        }
    }
    let mut out = OpenOptions::new().create(true).append(true).open(path).unwrap();
    writeln!(out, "{{\"loomVerify\":\"{root}\",\"prevObserved\":\"{prev}\"}}").unwrap();
}
