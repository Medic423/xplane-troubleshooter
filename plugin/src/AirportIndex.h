// AirportIndex - reads X-Plane's apt.dat and answers "which airports are near me?"
// No X-Plane SDK calls in here, so it can be tested outside the sim.
#pragma once
#include <string>
#include <vector>
#include <unordered_map>

struct Airport {
    std::string id;
    char   type;      // 'A' airport, 'S' seaplane base, 'H' heliport
    double lat, lon;
};

class AirportIndex {
public:
    // Reads apt.dat. Returns false if the file can't be opened.
    bool Load(const std::string& aptDatPath);

    // Indexes (into All()) of airports within radiusNm of lat/lon.
    void FindNear(double lat, double lon, double radiusNm, std::vector<int>& out) const;

    const std::vector<Airport>& All() const { return mAirports; }

    static double DistanceNm(double lat1, double lon1, double lat2, double lon2);

private:
    static int CellKey(int latCell, int lonCell) { return (latCell + 90) * 360 + (lonCell + 180); }
    std::vector<Airport> mAirports;
    std::unordered_map<int, std::vector<int>> mGrid;   // 1-degree cells
};
