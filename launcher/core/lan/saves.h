#pragma once

#include "launcher/core/import/data_import.h"

namespace pal4::launcher::lan {
// One serialized launcher session. The game and manual imports must be paused.
// Call pull in both directions, refreshing the manifest after the first commit.
class Saves {
  public:
    using Write = std::function<void(const char *, std::size_t)>;
    using Fetch = std::function<void(const std::string &, const Write &)>;
    Saves(const DataLocations &, const std::filesystem::path &stateDir, std::string localDeviceId);
    std::string manifest();
    void send(const std::string &key, const Write &write);
    unsigned pull(const std::string &peerId, const std::string &peerManifest, const Fetch &fetch);

  private:
    DataLocations locations_;
    std::filesystem::path history_;
    std::string id_;
};
} // namespace pal4::launcher::lan
