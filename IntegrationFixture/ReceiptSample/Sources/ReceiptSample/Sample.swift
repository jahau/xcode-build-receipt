public func sum(_ a: Int, _ b: Int) -> Int {
    let unused = a * 2  // deliberate warning: initialization of immutable value 'unused' was never used
    return a + b
}
