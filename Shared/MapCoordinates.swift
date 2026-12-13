import CoreLocation
import Foundation

/// Display adapter for the GCJ-02 basemap. Input is always raw WGS-84
/// from Core Location / Xcode GPX; never pass an already converted point.
enum MapCoordinates {
    static func gcj02(fromWGS84 coordinate: CLLocationCoordinate2D) -> CLLocationCoordinate2D {
        guard CLLocationCoordinate2DIsValid(coordinate),
              coordinate.longitude >= 72.004, coordinate.longitude <= 137.8347,
              coordinate.latitude >= 0.8293, coordinate.latitude <= 55.8271 else {
            return coordinate
        }

        // Conventional GCJ-02 approximation, matching generate_jiuli_run.py.
        let x = coordinate.longitude - 105
        let y = coordinate.latitude - 35
        let pi = Double.pi
        var latitudeOffset = -100 + 2 * x + 3 * y + 0.2 * y * y
            + 0.1 * x * y + 0.2 * sqrt(abs(x))
        latitudeOffset += (20 * sin(6 * x * pi) + 20 * sin(2 * x * pi)) * 2 / 3
        latitudeOffset += (20 * sin(y * pi) + 40 * sin(y * pi / 3)) * 2 / 3
        latitudeOffset += (160 * sin(y * pi / 12) + 320 * sin(y * pi / 30)) * 2 / 3

        var longitudeOffset = 300 + x + 2 * y + 0.1 * x * x
            + 0.1 * x * y + 0.1 * sqrt(abs(x))
        longitudeOffset += (20 * sin(6 * x * pi) + 20 * sin(2 * x * pi)) * 2 / 3
        longitudeOffset += (20 * sin(x * pi) + 40 * sin(x * pi / 3)) * 2 / 3
        longitudeOffset += (150 * sin(x * pi / 12) + 300 * sin(x * pi / 30)) * 2 / 3

        let semiMajorAxis = 6_378_245.0
        let eccentricitySquared = 0.006693421622965943
        let radians = coordinate.latitude * pi / 180
        let magic = 1 - eccentricitySquared * pow(sin(radians), 2)
        let root = sqrt(magic)
        latitudeOffset *= 180 / ((semiMajorAxis * (1 - eccentricitySquared) / (magic * root)) * pi)
        longitudeOffset *= 180 / ((semiMajorAxis / root) * cos(radians) * pi)
        return CLLocationCoordinate2D(
            latitude: coordinate.latitude + latitudeOffset,
            longitude: coordinate.longitude + longitudeOffset
        )
    }
}
