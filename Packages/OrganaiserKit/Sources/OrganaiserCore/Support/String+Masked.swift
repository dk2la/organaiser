extension String {
    /// A secret as settings show it: only its last four characters.
    var maskedSecret: String {
        // Short ones would be mostly revealed by their last four characters.
        count < 12 ? "••••" : "••••" + suffix(4)
    }
}
