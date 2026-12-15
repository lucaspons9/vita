import Foundation

/// Walking distance for display, in the user's locale: "4.6 km" (or "4,6 km"), "6 km" for whole km; under 1 km in meters, "750 m".
func formatKm(_ km: Double) -> String {
    let km = max(km, 0)
    if km < 0.995 {
        // Round to 10 m: "750 m", not "748 m".
        let meters = Int((km * 100).rounded()) * 10
        return "\(meters.formatted()) m"
    }
    return "\(km.formatted(.number.precision(.fractionLength(0...1)))) km"
}

/// Same as `formatKm`, from meters.
func formatMeters(_ meters: Double) -> String { formatKm(meters / 1000) }

func formatMeters(_ meters: Int) -> String { formatKm(Double(meters) / 1000) }
