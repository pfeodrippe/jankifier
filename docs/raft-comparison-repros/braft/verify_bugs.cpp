#include <algorithm>
#include <cassert>
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <iostream>
#include <map>
#include <vector>

struct LogId {
    int64_t index = 0;
    int64_t term = 0;
    LogId() = default;
    LogId(int64_t i, int64_t t) : index(i), term(t) {}
};
bool operator<(const LogId& lhs, const LogId& rhs) {
    if (lhs.term == rhs.term) return lhs.index < rhs.index;
    return lhs.term < rhs.term;
}
bool operator>(const LogId& a, const LogId& b) { return b < a; }

struct SimLogManager {
    LogId _disk_id;
    LogId _applied_id;
    std::vector<LogId> _logs_in_memory;

    // Exact logic from src/braft/log_manager.cpp:801-809
    void set_disk_id(const LogId& disk_id) {
        if (disk_id < _disk_id) {
            return;
        }
        _disk_id = disk_id;
        LogId clear_id = std::min(_disk_id, _applied_id);
        clear_memory_logs(clear_id);
    }
    // Exact logic from src/braft/log_manager.cpp:811-819
    void set_applied_id(const LogId& applied_id) {
        if (applied_id < _applied_id) {
            return;
        }
        _applied_id = applied_id;
        LogId clear_id = std::min(_disk_id, _applied_id);
        clear_memory_logs(clear_id);
    }
    void clear_memory_logs(const LogId& id) {
        while (!_logs_in_memory.empty() && !(_logs_in_memory.front() > id)) {
            _logs_in_memory.erase(_logs_in_memory.begin());
        }
    }
};

struct LastActiveTimestampCompare {
    bool operator()(const int64_t& a, const int64_t& b) { return a > b; }
};

int64_t braft_last_leader_active_timestamp(
        int server_id,
        const std::vector<int>& peers,
        const std::map<int, int64_t>& rpc_ts,
        int64_t monotonic_now) {
    std::vector<int64_t> last_rpc_send_timestamps;
    LastActiveTimestampCompare compare;
    for (size_t i = 0; i < peers.size(); i++) {
        if (peers[i] == server_id) {
            continue;
        }
        int64_t timestamp = rpc_ts.at(peers[i]);
        last_rpc_send_timestamps.push_back(timestamp);
        std::push_heap(last_rpc_send_timestamps.begin(), last_rpc_send_timestamps.end(), compare);
        if (last_rpc_send_timestamps.size() > peers.size() / 2) {
            std::pop_heap(last_rpc_send_timestamps.begin(), last_rpc_send_timestamps.end(), compare);
            last_rpc_send_timestamps.pop_back();
        }
    }
    if (last_rpc_send_timestamps.empty()) {
        return monotonic_now;
    }
    std::pop_heap(last_rpc_send_timestamps.begin(), last_rpc_send_timestamps.end(), compare);
    return last_rpc_send_timestamps.back();
}

// Exact LeaderLease logic from src/braft/lease.cpp:33-83
struct SimLeaderLease {
    enum InternalState { DISABLED, EXPIRED, NOT_READY, VALID, SUSPECT };
    struct LeaseInfo { InternalState state; int64_t term; int64_t lease_epoch; };
    int64_t _election_timeout_ms = 1000;
    int64_t _last_active_timestamp = 0;
    int64_t _term = 0;
    int64_t _lease_epoch = 0;

    void on_leader_start(int64_t term) { ++_lease_epoch; _term = term; _last_active_timestamp = 0; }
    void on_leader_stop() { _last_active_timestamp = 0; _term = 0; }
    void on_lease_start(int64_t epoch, int64_t ts) {
        if (_term == 0 || epoch != _lease_epoch) return;
        _last_active_timestamp = ts;
    }
    void renew(int64_t ts) { _last_active_timestamp = ts; }
    void get_lease_info(LeaseInfo* info, int64_t now) {
        info->term = 0; info->lease_epoch = 0;
        if (_term == 0) { info->state = EXPIRED; return; }
        if (_last_active_timestamp == 0) { info->state = NOT_READY; return; }
        if (now < _last_active_timestamp + _election_timeout_ms) {
            info->term = _term; info->lease_epoch = _lease_epoch; info->state = VALID;
        } else {
            info->state = SUSPECT;
        }
    }
};

void check_list_segments_underflow() {
    struct FakeDirent {
        char pad[8] = {'.', 't', 'm', 'p', '.', 't', 'm', 'p'};
        char d_name[16] = ".";
    } de;
    size_t len = strlen(de.d_name);
    size_t suffix_len = strlen(".tmp");
    size_t offset = len - suffix_len; // unsigned underflow!
    const char* ptr = de.d_name + offset;
    std::cout << "[Repro 4 - list_segments] name=\"" << de.d_name
              << "\" strlen=" << len << " offset(size_t)=" << offset
              << " ptr - d_name=" << (ptrdiff_t)(ptr - de.d_name)
              << " strncmp(.tmp)=" << strncmp(ptr, ".tmp", suffix_len) << "\n";
}

void check_peerid_parse_overflow() {
    struct Frame {
        char ip_str[64];
        uint64_t canary;
    } frame;
    memset(frame.ip_str, 0, sizeof(frame.ip_str));
    frame.canary = 0xDEADBEEFCAFEBABEULL;
    std::string malicious(80, 'A');
    malicious += ":8000:0:0";
    int port = 0, idx = 0, value = 0;
    sscanf(malicious.c_str(), "%[^:]%*[:]%d%*[:]%d%*[:]%d", frame.ip_str, &port, &idx, &value);
    std::cout << "[Repro 5 - PeerId::parse] canary before=0xdeadbeefcafebabe after=0x"
              << std::hex << frame.canary << std::dec << " (CORRUPTED="
              << (frame.canary != 0xDEADBEEFCAFEBABEULL) << ")\n";
    assert(frame.canary != 0xDEADBEEFCAFEBABEULL);
}

int main() {
    // Repro 1: set_disk_id
    SimLogManager lm;
    lm._disk_id = LogId(5, 2);
    lm.set_disk_id(LogId(1, 1));
    std::cout << "[Repro 1a - set_disk_id] after truncate_suffix(0)+append(1,1): _disk_id=("
              << lm._disk_id.index << "," << lm._disk_id.term << ") [expected (1,1), BUG: stuck at (5,2)!]\n";
    assert(lm._disk_id.index == 5 && lm._disk_id.term == 2);

    lm._logs_in_memory.push_back(LogId(2, 1));
    lm.set_applied_id(LogId(2, 1));
    std::cout << "[Repro 1b - premature eviction] _logs_in_memory.size() after set_applied_id(2,1) "
                 "with unflushed (2,1): " << lm._logs_in_memory.size()
              << " [expected 1, BUG: 0 (evicted before disk write!)]\n";
    assert(lm._logs_in_memory.empty());

    // Repro 2: LeaderLease TOCTOU NOT_READY -> VALID
    SimLeaderLease ll;
    ll.on_leader_start(1);
    ll.on_lease_start(1, 1000);
    SimLeaderLease::LeaseInfo t1_info;
    ll.get_lease_info(&t1_info, 2500); // Thread 1 fast path -> SUSPECT
    assert(t1_info.state == SimLeaderLease::SUSPECT);
    // Before Thread 1 grabs NodeImpl::_mutex: step down, then become_leader(term=3)
    ll.on_leader_stop();
    ll.on_leader_start(3); // lease_epoch=2, _last_active_timestamp=0 -> NOT_READY!
    SimLeaderLease::LeaseInfo check_nr;
    ll.get_lease_info(&check_nr, 2501);
    assert(check_nr.state == SimLeaderLease::NOT_READY);
    // Thread 1 now acquires NodeImpl::_mutex, sees _state==STATE_LEADER, calls renew(now=2501) from Replicator::start()!
    ll.renew(2501);
    ll.get_lease_info(&t1_info, 2501);
    std::cout << "[Repro 2 - LeaderLease TOCTOU] state before on_leader_start: "
              << (t1_info.state == SimLeaderLease::VALID ? "LEASE_VALID" : "OTHER")
              << " term=" << t1_info.term << " epoch=" << t1_info.lease_epoch
              << " [BUG: flipped NOT_READY -> VALID before commit/apply!]\n";
    assert(t1_info.state == SimLeaderLease::VALID && t1_info.term == 3 && t1_info.lease_epoch == 2);

    // Repro 3: last_leader_active_timestamp self-removed leader
    int64_t now = 1220;
    int64_t ts_3 = braft_last_leader_active_timestamp(1, {2, 3, 4}, {{2, 1215}, {3, 0}, {4, 0}}, now);
    int64_t ts_1 = braft_last_leader_active_timestamp(1, {2}, {{2, 0}}, now);
    int64_t ts_2 = braft_last_leader_active_timestamp(1, {2, 3}, {{2, 1215}, {3, 0}}, now);
    std::cout << "[Repro 3 - last_leader_active_timestamp self-removed] N=3:" << ts_3
              << " (exp 0), N=1:" << ts_1 << " (exp 0), N=2:" << ts_2 << " (exp 0)\n";
    assert(ts_3 == 1215 && ts_1 == now && ts_2 == 1215);

    check_list_segments_underflow();
    check_peerid_parse_overflow();
    return 0;
}
