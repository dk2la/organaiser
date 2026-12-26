extension Sequence {
    /// The same as `sorted(by:).prefix(count)`, without sorting the rest: for the few results that show of many.
    func first(_ count: Int, by isBefore: (Element, Element) -> Bool) -> [Element] {
        guard count > 0 else { return [] }
        var first: [Element] = []
        for element in self {
            if first.count == count {
                guard isBefore(element, first[count - 1]) else { continue }
                first.removeLast()
            }
            // Behind those that are equal to it, as in a sort that keeps their order.
            var (low, high) = (0, first.count)
            while low < high {
                let middle = (low + high) / 2
                if isBefore(element, first[middle]) { high = middle } else { low = middle + 1 }
            }
            first.insert(element, at: low)
        }
        return first
    }
}
