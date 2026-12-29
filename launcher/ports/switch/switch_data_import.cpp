#include "switch_data_import.h"
#include <algorithm>
#include <array>
#include <fstream>
#include <stdexcept>

namespace pal4::switch_game {
namespace fs = std::filesystem;

std::vector<fs::path> PackageStore::FindPackages(const char *extension) const {
    // Never crawl Nintendo or game-data subtrees on a slow SD card.
    std::vector<fs::path> packages;
    for (const fs::path &dir :
         std::array<fs::path, 4>{sd, sd / "switch", sd / "switch/pal4-vulkan", locations.root}) {
        std::error_code error;
        for (fs::directory_iterator it(dir, error), end; !error && it != end; it.increment(error)) {
            auto ext = it->path().extension().string();
            for (char &c : ext)
                if (c >= 'A' && c <= 'Z')
                    c = char(c - 'A' + 'a');
            if (ext == extension && fs::is_regular_file(it->symlink_status(error)))
                packages.push_back(it->path());
        }
    }
    std::sort(packages.begin(), packages.end());
    return packages;
}

DataImportResult PackageStore::Import(const fs::path &package, bool standalone, bool option,
                                      const launcher::DataProgress &progress) const {
    if (!fs::is_regular_file(fs::symlink_status(package)))
        throw std::runtime_error(standalone ? "请选择 SD 卡上的存档包" : "请选择 SD 卡上的数据包");
    std::ifstream in(package, std::ios::binary);
    if (!in)
        throw std::runtime_error(standalone ? "无法读取 SD 卡存档包" : "无法读取 SD 卡数据包");
    return standalone ? launcher::ImportSavePackage(locations, in, option, progress)
                      : launcher::ImportDataPackage(locations, in, option, progress);
}
} // namespace pal4::switch_game
