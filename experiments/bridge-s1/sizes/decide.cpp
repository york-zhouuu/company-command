// Text only. The publisher adapter supplies all tokens including the assistant prefix.
// Every complete prompt is one fresh, unsplit sequence with one output position.
#include "llama.h"
#include <algorithm>
#include <cmath>
#include <iomanip>
#include <iostream>
#include <vector>

int main(int argc, char **argv) {
    if (argc != 3) return 1;
    const int limit = std::stoi(argv[2]);
    llama_backend_init();
    auto mp = llama_model_default_params();
    mp.n_gpu_layers = 999;
    auto *model = llama_model_load_from_file(argv[1], mp);
    if (!model) return 2;
    const int vocab = llama_vocab_n_tokens(llama_model_get_vocab(model));
    auto cp = llama_context_default_params();
    cp.n_ctx = cp.n_batch = cp.n_ubatch = limit;
    cp.n_seq_max = 1;
    cp.flash_attn_type = LLAMA_FLASH_ATTN_TYPE_ENABLED;
    auto *ctx = llama_init_from_model(model, cp);
    if (!ctx || llama_get_causal_attn(ctx) || llama_n_ubatch(ctx) < unsigned(limit)) return 3;
    auto *batch = llama_batch_ext_init(ctx);
    if (!batch) return 4;
    std::cout << "READY " << vocab << std::endl;
    int n, m;
    while (std::cin >> n >> m) {
        if (n < 1 || n >= limit || m < 2 || m > 256) return 5;
        auto mem = llama_get_memory(ctx);
        if (mem) llama_memory_clear(mem, true);
        llama_batch_ext_clear(batch);
        for (int i = 0; i < n; ++i) {
            llama_token token;
            if (!(std::cin >> token) || token < 0 || token >= vocab) return 6;
            const int j = llama_batch_ext_add_token(batch, 0, token);
            if (i != j) return 7;
            const llama_pos pos = i;
            llama_batch_ext_set_pos(batch, j, &pos);
        }
        std::vector<int> labels(m);
        for (auto &id : labels)
            if (!(std::cin >> id) || id < 0 || id >= vocab) return 8;
        llama_batch_ext_set_output_logits(batch,n-1,true);
        if (llama_process(ctx, LLAMA_PROCESS_TYPE_DECODE, batch)) return 9;
        auto *logits = llama_get_logits_ith(ctx, -1);
        if (!logits) return 10;
        const double peak = *std::max_element(logits, logits + vocab);
        double denom = 0;
        for (int i=0; i<vocab; ++i) denom += std::exp(double(logits[i]) - peak);
        const double z = peak + std::log(denom);
        std::cout << std::setprecision(16) << n;
        for (const int id : labels) std::cout << ' ' << logits[id] - z;
        std::cout << std::endl;
    }
    llama_batch_ext_free(batch);
    llama_free(ctx);
    llama_model_free(model);
    llama_backend_free();
    return 0;
}
