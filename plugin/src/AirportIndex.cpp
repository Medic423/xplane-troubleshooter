#include "AirportIndex.h"
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <cmath>

static const double kPi = 3.14159265358979323846;

// Locale-proof number parser (X-Plane or another plugin could change the C locale,
// which would make ParseNum() expect commas instead of dots).
static double ParseNum(const char* p)
{
    double sign = 1, v = 0;
    if (*p == '-') { sign = -1; p++; } else if (*p == '+') p++;
    while (*p >= '0' && *p <= '9') v = v * 10 + (*p++ - '0');
    if (*p == '.') {
        p++; double scale = 0.1;
        while (*p >= '0' && *p <= '9') { v += (*p++ - '0') * scale; scale *= 0.1; }
    }
    return sign * v;
}

// Only these row codes matter; checking the start of the line is far cheaper than tokenizing.
static bool Interesting(const char* l)
{
    if (l[0] == '1' && l[1] == ' ') return true;                                     // 1    airport
    if (l[0] == '1' && (l[1] == '6' || l[1] == '7') && l[2] == ' ') return true;     // 16/17 seaplane/heliport
    if (l[0] == '1' && l[1] == '0' && (l[2] >= '0' && l[2] <= '2') && l[3] == ' ') return true;  // 100-102 runways/helipads
    if (l[0] == '1' && l[1] == '3' && l[2] == '0' && l[3] == '2' && l[4] == ' ') return true;    // 1302 metadata
    return false;
}

// Split a line into whitespace-separated tokens (pointers into the buffer).
static int Tokenize(char* line, char** tok, int maxTok)
{
    int n = 0;
    char* p = line;
    while (*p && n < maxTok) {
        while (*p == ' ' || *p == '\t' || *p == '\r' || *p == '\n') *p++ = 0;
        if (!*p) break;
        tok[n++] = p;
        while (*p && *p != ' ' && *p != '\t' && *p != '\r' && *p != '\n') p++;
    }
    return n;
}

bool AirportIndex::Load(const std::string& path)
{
    FILE* f = fopen(path.c_str(), "rb");
    if (!f) return false;
    setvbuf(f, nullptr, _IOFBF, 1 << 20);

    mAirports.clear(); mGrid.clear();
    mAirports.reserve(40000);

    std::string id; char type = 0;
    bool haveFallback = false;
    double fLat = 0, fLon = 0, datumLat = 0, datumLon = 0;
    bool haveDatumLat = false, haveDatumLon = false;

    auto flush = [&]() {
        if (id.empty()) return;
        double la, lo;
        if (haveDatumLat && haveDatumLon) { la = datumLat; lo = datumLon; }
        else if (haveFallback)            { la = fLat; lo = fLon; }
        else return;
        mAirports.push_back({ id, type, la, lo });
    };

    static char line[8192];
    char* tok[24];
    while (fgets(line, sizeof(line), f)) {
        if (!Interesting(line)) continue;
        int n = Tokenize(line, tok, 24);
        if (n < 2) continue;
        const char* c = tok[0];

        if (!strcmp(c, "1") || !strcmp(c, "16") || !strcmp(c, "17")) {
            flush();
            id = (n >= 5) ? tok[4] : "";
            type = (c[1] == 0) ? 'A' : (c[1] == '6' ? 'S' : 'H');
            haveDatumLat = haveDatumLon = haveFallback = false;
        }
        else if (!strcmp(c, "1302") && n >= 3) {
            if (!strcmp(tok[1], "datum_lat")) { datumLat = ParseNum(tok[2]); haveDatumLat = true; }
            else if (!strcmp(tok[1], "datum_lon")) { datumLon = ParseNum(tok[2]); haveDatumLon = true; }
        }
        else if (!haveFallback) {
            if (!strcmp(c, "100") && n >= 20) {
                fLat = (ParseNum(tok[9]) + ParseNum(tok[18])) / 2; fLon = (ParseNum(tok[10]) + ParseNum(tok[19])) / 2; haveFallback = true;
            } else if (!strcmp(c, "101") && n >= 9) {
                fLat = (ParseNum(tok[4]) + ParseNum(tok[7])) / 2; fLon = (ParseNum(tok[5]) + ParseNum(tok[8])) / 2; haveFallback = true;
            } else if (!strcmp(c, "102") && n >= 4) {
                fLat = ParseNum(tok[2]); fLon = ParseNum(tok[3]); haveFallback = true;
            }
        }
    }
    flush();
    fclose(f);

    for (int i = 0; i < (int)mAirports.size(); i++) {
        const Airport& a = mAirports[i];
        mGrid[CellKey((int)std::floor(a.lat), (int)std::floor(a.lon))].push_back(i);
    }
    return !mAirports.empty();
}

double AirportIndex::DistanceNm(double lat1, double lon1, double lat2, double lon2)
{
    double cl = std::cos((lat1 + lat2) / 2 * kPi / 180);
    double dx = (lon2 - lon1) * cl * 60.0;
    double dy = (lat2 - lat1) * 60.0;
    return std::sqrt(dx * dx + dy * dy);
}

void AirportIndex::FindNear(double lat, double lon, double radiusNm, std::vector<int>& out) const
{
    out.clear();
    int la = (int)std::floor(lat), lo = (int)std::floor(lon);
    for (int dla = -1; dla <= 1; dla++) {
        for (int dlo = -1; dlo <= 1; dlo++) {
            int cLon = lo + dlo;
            if (cLon < -180) cLon += 360;
            if (cLon >= 180) cLon -= 360;
            auto it = mGrid.find(CellKey(la + dla, cLon));
            if (it == mGrid.end()) continue;
            for (int i : it->second) {
                const Airport& a = mAirports[i];
                if (DistanceNm(lat, lon, a.lat, a.lon) <= radiusNm) out.push_back(i);
            }
        }
    }
}
