extension Array where Element: Equatable {

    /// Returns an array where only the first instance of any duplicated element is included.
    package var removingDuplicates: Self {
        reduce([]) { $0.contains($1) ? $0 : $0 + [$1] }
    }
}
