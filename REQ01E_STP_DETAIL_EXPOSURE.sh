# Author : Ardyanto
# Modified : 11-20-2026
# Description : REQ01 - STP Detail Exposure V1.0 - Extract Step 1-15
#!/usr/bin/env bash

set +x
set -Eeuo pipefail

# ============================================================
# STP DETAIL EXPOSURE V1.0 - EXTRACT STEP 1 S.D. STEP 15
# Adaptasi struktur shell REQ01A STP Trading Limit Razor:
# - BACK_DATE dan Working Calendar
# - validasi input
# - single log
# - progress bar dan spinner
# - ringkasan proses dan interrupt handler
#
# Source:
#   Snapshot
#   PortfolioSummary
#   TradeContributionSummary
#   TradeSummary
#
# Output:
#   1. Snapshot KPEI EOD
#   2. PortfolioSummary Exposure
#   3. TradeContributionSummary terfilter
#   4. TradeSummary Equity
#   5. TradeSummary SBL
#   5. TradeSummary SBL
#   6. TradeSummary SPAN (Market = Derivative)
#   7. PortfolioSummary SPAN
#
# Step 4: TradeSummary Equity; Step 5: TradeSummary SBL; Step 6: TradeSummary SPAN.
# ============================================================

BACK_DATE="${1:-}"
if [[ -z "$BACK_DATE" ]]; then
    echo "ERROR: Parameter BACK_DATE belum diberikan." >&2
    echo "Contoh: bash $0 1" >&2
    exit 1
fi

if ! [[ "$BACK_DATE" =~ ^[0-9]+$ ]]; then
    echo "ERROR: BACK_DATE harus berupa angka jumlah hari ke belakang." >&2
    exit 1
fi

TARGET_DATE=$(date -d "${BACK_DATE} days ago" +"%Y-%m-%d") || {
    echo "ERROR: BACK_DATE tidak valid: ${BACK_DATE}" >&2
    exit 1
}

WORKING_CALENDAR="/data/KPEI/data/working_calendar.csv"
INPUT_BASE="/data/KPEI/data/razorcsv"
HOME_DIR="/home/paques/cli_3_1_23"

if [[ ! -s "$WORKING_CALENDAR" ]]; then
    echo "ERROR: Working Calendar tidak ditemukan atau kosong: ${WORKING_CALENDAR}" >&2
    exit 1
fi

# Cari Working Day terbaru pada/sebelum TARGET_DATE yang memiliki
# keempat file source dan seluruh file tidak kosong.
tanggal=""
selected_date=""

while IFS= read -r calendar_date; do
    [[ -n "$calendar_date" ]] || continue

    candidate="${calendar_date//-/}"
    candidate_input="${INPUT_BASE}/${candidate}"

    candidate_snapshot="${candidate_input}/Snapshot_${candidate}.csv"
    candidate_portfolio="${candidate_input}/PortfolioSummary_${candidate}.csv"
    candidate_tcs="${candidate_input}/TradeContributionSummary_${candidate}.csv"
    candidate_tradesummary="${candidate_input}/TradeSummary_${candidate}.csv"
    if [[ -s "$candidate_snapshot" &&
          -s "$candidate_portfolio" &&
          -s "$candidate_tcs" &&
          -s "$candidate_tradesummary" ]]; then
        tanggal="$candidate"
        selected_date="$calendar_date"
        break
    fi
done < <(
    awk -F',' -v target="$TARGET_DATE" '
        NR == 1 { next }
        {
            gsub(/\r/, "", $1)
            if ($1 ~ /^[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]$/ &&
                $1 <= target) print $1
        }
    ' "$WORKING_CALENDAR" | sort -u -r
)

if [[ -z "$tanggal" ]]; then
    echo "ERROR: Tidak ditemukan Working Day dengan seluruh file source yang dibutuhkan lengkap pada/sebelum ${TARGET_DATE}." >&2
    exit 1
fi

FOLDER_INPUT="${INPUT_BASE}/${tanggal}"
FOLDER_OUTPUT="/data/KPEI/output_dev/PDS/${tanggal}"
LOG_DIR="/home/paques/script/ews/sh/logs/${tanggal}"

mkdir -p "$FOLDER_OUTPUT" "$LOG_DIR"

SNAPSHOT="${FOLDER_INPUT}/Snapshot_${tanggal}.csv"
PORTFOLIOSUMMARY="${FOLDER_INPUT}/PortfolioSummary_${tanggal}.csv"
TRADECONTRIBUTION="${FOLDER_INPUT}/TradeContributionSummary_${tanggal}.csv"
TRADESUMMARY="${FOLDER_INPUT}/TradeSummary_${tanggal}.csv"


OUT_SNAPSHOT_NAME="Snapshot_${tanggal}"
OUT_PSE_NAME="PortfolioSummary_Exposure_${tanggal}"
OUT_TCS_NAME="TradeContributionSummary_Output_${tanggal}"
OUT_TSE_EQ_NAME="TradeSummary_Equity_${tanggal}"
OUT_TSE_SBL_NAME="TradeSummary_SBL_${tanggal}"
OUT_TSE_SPAN_NAME="TradeSummary_SPAN_${tanggal}"
OUT_PSS_SPAN_NAME="PortfolioSummary_SPAN_${tanggal}"
stg_portfolio_summary_name="stg_portfolio_summary_${tanggal}"
OUT_UNIT1_NAME="Unit_1_${tanggal}"
OUT_STG_PORTFOLIO_EXPOSURE_EQ_NAME="STG_PortfolioSummary_Exposure_EQ_${tanggal}"
OUT_MERGE_UNIT1_PSE_EQ_NAME="Merge_Staging_PortfolioSummary_Exposure_EQ_${tanggal}"
OUT_UNIT1_SBL_NAME="Unit_1_SBL_${tanggal}"
OUT_STG_RZ_PORTFOLIO_EXPOSURE_NAME="STG_RZPortfolioSummary_Exposure_${tanggal}"
OUT_MERGE_UNIT1_SBL_RZ_NAME="Merge_Staging_RZPortfolioSummary_Exposure_SBL_${tanggal}"
OUT_UNIT2_NAME="Unit_2_${tanggal}"
OUT_STG_RZ_PORTFOLIO_EXPOSURE_SPAN_NAME="STG_RZPortfolioSummary_Exposure_SPAN_${tanggal}"
OUT_MERGE_UNIT2_SPAN_NAME="Merge_Unit2_STG_RZPortfolioSummary_Exposure_SPAN_${tanggal}"
OUT_UNION_ALL_NAME="Fact_STP_Detail_Exposure_${tanggal}"

# Default date range follows the supplied SQL; override through environment if needed.
PSE_EQ_DATE_FROM="${PSE_EQ_DATE_FROM:-2018-11-28}"
PSE_EQ_DATE_TO="${PSE_EQ_DATE_TO:-2018-11-30}"
SPAN_DATE_FROM="${SPAN_DATE_FROM:-2018-11-28}"
SPAN_DATE_TO="${SPAN_DATE_TO:-2018-11-30}"

OUT_SNAPSHOT="${FOLDER_OUTPUT}/${OUT_SNAPSHOT_NAME}.csv"
OUT_PSE="${FOLDER_OUTPUT}/${OUT_PSE_NAME}.csv"
OUT_TCS="${FOLDER_OUTPUT}/${OUT_TCS_NAME}.csv"
OUT_TSE_EQ="${FOLDER_OUTPUT}/${OUT_TSE_EQ_NAME}.csv"
OUT_TSE_SBL="${FOLDER_OUTPUT}/${OUT_TSE_SBL_NAME}.csv"
OUT_TSE_SPAN="${FOLDER_OUTPUT}/${OUT_TSE_SPAN_NAME}.csv"
OUT_PSS_SPAN="${FOLDER_OUTPUT}/${OUT_PSS_SPAN_NAME}.csv"
stg_portfolio_summary="${FOLDER_OUTPUT}/${stg_portfolio_summary_name}.csv"
OUT_UNIT1="${FOLDER_OUTPUT}/${OUT_UNIT1_NAME}.csv"
OUT_STG_PORTFOLIO_EXPOSURE_EQ="${FOLDER_OUTPUT}/${OUT_STG_PORTFOLIO_EXPOSURE_EQ_NAME}.csv"
OUT_MERGE_UNIT1_PSE_EQ="${FOLDER_OUTPUT}/${OUT_MERGE_UNIT1_PSE_EQ_NAME}.csv"
OUT_UNIT1_SBL="${FOLDER_OUTPUT}/${OUT_UNIT1_SBL_NAME}.csv"
OUT_STG_RZ_PORTFOLIO_EXPOSURE="${FOLDER_OUTPUT}/${OUT_STG_RZ_PORTFOLIO_EXPOSURE_NAME}.csv"
OUT_MERGE_UNIT1_SBL_RZ="${FOLDER_OUTPUT}/${OUT_MERGE_UNIT1_SBL_RZ_NAME}.csv"
OUT_UNIT2="${FOLDER_OUTPUT}/${OUT_UNIT2_NAME}.csv"
OUT_STG_RZ_PORTFOLIO_EXPOSURE_SPAN="${FOLDER_OUTPUT}/${OUT_STG_RZ_PORTFOLIO_EXPOSURE_SPAN_NAME}.csv"
OUT_MERGE_UNIT2_SPAN="${FOLDER_OUTPUT}/${OUT_MERGE_UNIT2_SPAN_NAME}.csv"
OUT_UNION_ALL="${FOLDER_OUTPUT}/${OUT_UNION_ALL_NAME}.csv"

LOG_FILE="${LOG_DIR}/STP_Detail_Exposure_${tanggal}.log"

START_TIME=$(date +%s)
snapshotId=""
valueDate=""
SPINNER_PID=""
CHILD_PID=""
CURRENT_STAGE=""
FAILED_MESSAGE=""
OUTPUT_COUNT=0
TOTAL_OUTPUT_ROWS=0

# Terminal progress disimpan di FD 3; semua detail proses masuk satu log.
if [[ -t 1 ]]; then
    exec 3>&1
else
    exec 3>/dev/null
fi
exec > "$LOG_FILE" 2>&1

log() {
    printf '[%s] %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$*"
}

duration_human() {
    local seconds="$1"
    printf '%s menit %s detik' "$((seconds / 60))" "$((seconds % 60))"
}

# Hitung data row CSV secara fisik (jumlah baris dikurangi header).
# Catatan: CSV dengan newline di dalam quoted field dapat membuat hitungan fisik berbeda dari record logis.
csv_data_rows() {
    local csv_file="$1"
    if [[ ! -f "$csv_file" ]]; then
        printf 'MISSING'
        return 0
    fi
    local line_count
    line_count=$(wc -l < "$csv_file")
    if (( line_count > 0 )); then
        printf '%s' "$((line_count - 1))"
    else
        printf '0'
    fi
}

log_csv_detail() {
    local label="$1"
    local csv_file="$2"
    if [[ -f "$csv_file" ]]; then
        log "${label} | file=${csv_file} | data_rows=$(csv_data_rows "$csv_file") | physical_lines=$(wc -l < "$csv_file") | size=$(du -h "$csv_file" | awk '{print $1}')"
        log "${label} | header=$(head -n 1 "$csv_file" | tr -d '\r')"
    else
        log "${label} | file=${csv_file} | STATUS=MISSING"
    fi
}

show_progress() {
    local percent="$1"
    local message="$2"
    local width=30 filled empty bar spaces
    filled=$((percent * width / 100))
    empty=$((width - filled))
    printf -v bar '%*s' "$filled" ''
    bar="${bar// /#}"
    printf -v spaces '%*s' "$empty" ''
    # Hapus sisa teks sebelumnya agar progress selalu menempati satu baris.
    printf '\r\033[K[\033[32m%-*s\033[0m%s] %3d%% - %s' \
        "$width" "$bar" "$spaces" "$percent" "$message" >&3
}

start_progress_spinner() {
    local percent="$1" message="$2"
    (
        local frames='|/-\\' i=0 width=30 filled empty bar spaces frame
        filled=$((percent * width / 100))
        empty=$((width - filled))
        printf -v bar '%*s' "$filled" ''
        bar="${bar// /#}"
        printf -v spaces '%*s' "$empty" ''
        while :; do
            frame="${frames:i%4:1}"
            printf '\r[\033[32m%-*s\033[0m%s] %3d%% - %-45s %s' \
                "$width" "$bar" "$spaces" "$percent" "$message" "$frame" >&3
            i=$((i + 1))
            sleep 0.15
        done
    ) &
    SPINNER_PID=$!
}

stop_progress_spinner() {
    if [[ -n "${SPINNER_PID:-}" ]]; then
        kill "$SPINNER_PID" 2>/dev/null || true
        wait "$SPINNER_PID" 2>/dev/null || true
        SPINNER_PID=""
    fi
    printf '\r' >&3
}

print_summary() {
    local status="$1"
    local message="${2:-}"
    local elapsed=$(( $(date +%s) - START_TIME ))

    log "================================================================"
    log "       STP DETAIL EXPOSURE - PROCESS SUMMARY"
    log "================================================================"
    log "Status              : ${status}"
    [[ -n "$message" ]] && log "Keterangan          : ${message}"
    log "Processing Date     : ${tanggal}"
    log "Selected Working Day: ${selected_date}"
    log "Snapshot ID         : ${snapshotId:-belum tersedia}"
    log "Value Date          : ${valueDate:-belum tersedia}"
    log "Completed Outputs   : ${OUTPUT_COUNT} (hasil extract)"
    log "Total Output Rows   : ${TOTAL_OUTPUT_ROWS}"
    log "Output Directory    : ${FOLDER_OUTPUT}"
    log "Current Stage       : ${CURRENT_STAGE:--}"
    log "Step Status:"
    local step_label
    local -a step_labels=(
        "Baca Snapshot KPEI EOD"
        "Extract PortfolioSummary Exposure"
        "Extract TradeContributionSummary"
        "Extract TradeSummary Equity"
        "Extract TradeSummary SBL"
        "Extract TradeSummary SPAN"
        "Extract PortfolioSummary SPAN"
        "Pembentukan Unit 1"
        "Pembentukan staging Exposure EQ"
        "Merge staging Exposure EQ dengan Unit 1"
        "Pembentukan Unit 1 SBL"
        "Pembentukan staging Exposure SBL"
        "Merge staging Exposure SBL dengan Unit 1 SBL"
        "Pembentukan Unit 2 SPAN"
        "Pembentukan staging Exposure SPAN"
        "Merge staging Exposure SPAN dengan Unit 2"
        "UNION ALL hasil EQ, SBL, dan SPAN"
    )
    local i
    for i in "${!step_labels[@]}"; do
        if [[ "$status" == "SUCCESS" ]]; then
            log "  Step $((i + 1)) - ${step_labels[$i]}: SUCCESS"
        else
            log "  Step $((i + 1)) - ${step_labels[$i]}: lihat detail log"
        fi
    done
    log "Total Duration      : ${elapsed} seconds ($(duration_human "$elapsed"))"
    log "Log File            : ${LOG_FILE}"
    log "================================================================"
}

fail() {
    local message="$1"
    local code="${2:-1}"
    trap - ERR
    stop_progress_spinner
    log "ERROR: ${message}"
    print_summary "FAILED" "$message"
    {
        printf '\n============================================================\n'
        printf 'PROCESS FAILED (Exit Code: %s)\n' "$code"
        printf 'Stage   : %s\n' "${CURRENT_STAGE:--}"
        printf 'Reason  : %s\n' "$message"
        printf 'Log     : %s\n' "$LOG_FILE"
        printf '%s\n' '--- Detail log terakhir ---'
        tail -n 35 "$LOG_FILE"
        printf '============================================================\n'
    } >&3
    exit "$code"
}

handle_interrupt() {
    local signal_name="$1"
    trap - INT TERM ERR
    set +e
    stop_progress_spinner
    printf '\nMenerima %s. Menghentikan proses...\n' "$signal_name" >&3

    if [[ -n "${CHILD_PID:-}" ]] && kill -0 "$CHILD_PID" 2>/dev/null; then
        kill -TERM "$CHILD_PID" 2>/dev/null || true
        for _ in {1..20}; do
            kill -0 "$CHILD_PID" 2>/dev/null || break
            sleep 0.1
        done
        if kill -0 "$CHILD_PID" 2>/dev/null; then
            kill -KILL "$CHILD_PID" 2>/dev/null || true
        fi
        wait "$CHILD_PID" 2>/dev/null || true
        CHILD_PID=""
    fi

    log "INTERRUPTED: Proses dihentikan melalui ${signal_name}."
    print_summary "INTERRUPTED" "Proses dihentikan oleh user (${signal_name})."
    printf '\nProses dihentikan. Log: %s\n' "$LOG_FILE" >&3
    exit 130
}

on_unexpected_error() {
    local code="$1"
    local line="$2"
    local command="$3"
    fail "Unexpected error pada baris ${line}, command: ${command}" "$code"
}

trap 'handle_interrupt SIGINT' INT
trap 'handle_interrupt SIGTERM' TERM
trap 'on_unexpected_error "$?" "$LINENO" "$BASH_COMMAND"' ERR

# Jalankan satu query Paques CLI, menunggu proses, lalu pastikan output terbentuk.
run_paques_stage() {
    local stage_no="$1"
    local stage_name="$2"
    local query_text="$3"
    local expected_file="$4"
    local progress_percent="$5"
    local start end status rows query_log_file

    CURRENT_STAGE="STEP ${stage_no}: ${stage_name}"
    start=$(date +%s)
    query_log_file="${LOG_DIR}/STEP_${stage_no}_QUERY_$(date '+%Y%m%d_%H%M%S').pql"

    log "----------------------------------------------------------------"
    log "${CURRENT_STAGE}"
    log "Expected output: ${expected_file}"
    log "Started: $(date '+%Y-%m-%d %H:%M:%S')"
    log "QUERY INPUT SOURCES (CSV source files referenced by this step):"
    local source_file source_no=0
    while IFS= read -r source_file; do
        [[ -n "$source_file" ]] || continue
        source_no=$((source_no + 1))
        log_csv_detail "STEP ${stage_no} INPUT ${source_no}" "$source_file"
    done < <(printf '%s\n' "$query_text" | grep -oE "(SEARCH FROM CSV|FROM CSV) '[^']+'" | sed -E "s/^(SEARCH )?FROM CSV '//; s/'$//" | sort -u)
    if (( source_no == 0 )); then
        log "STEP ${stage_no} INPUT: Tidak ada path 'FROM CSV' terdeteksi pada query; lihat query lengkap di bawah."
    fi

    # Simpan query persis seperti yang dikirim ke Paques CLI.
    printf '%s\\n' "$query_text" > "$query_log_file"
    log "Query file: ${query_log_file}"
    log "----- QUERY BEGIN (line-numbered) -----"
    while IFS= read -r query_line; do
        log "$query_line"
    done < <(awk '{ printf "%4d | %s\\n", NR, $0 }' "$query_log_file")
    log "----- QUERY END -----"

    start_progress_spinner "$progress_percent" "$stage_name"

    # Hapus output lama agar validasi memastikan file berasal dari eksekusi ini.
    rm -f "$expected_file"

    ./paquesCLI -core=5 -queryString="$query_text" \
        -destDir="${FOLDER_OUTPUT}" -wHeader=true -logLevel=3 &
    CHILD_PID=$!

    if wait "$CHILD_PID"; then
        status=0
    else
        status=$?
    fi
    CHILD_PID=""

    stop_progress_spinner
    end=$(date +%s)

    if [[ "$status" -ne 0 ]]; then
        fail "Paques CLI gagal pada ${CURRENT_STAGE}. Exit Code: ${status}" "$status"
    fi

    if [[ ! -s "$expected_file" ]]; then
        fail "Output tidak ditemukan atau kosong pada ${CURRENT_STAGE}: ${expected_file}"
    fi

    rows=$(( $(wc -l < "$expected_file") - 1 ))
    OUTPUT_COUNT=$((OUTPUT_COUNT + 1))
    TOTAL_OUTPUT_ROWS=$((TOTAL_OUTPUT_ROWS + rows))

    log "STATUS   : SUCCESS"
    log "DURATION : $((end - start)) seconds"
    log "OUTPUT   : ${expected_file}"
    log "SIZE     : $(du -h "$expected_file" | awk '{print $1}')"
    log "ROWS     : ${rows}"
    log "OUTPUT PHYSICAL LINES: $(wc -l < "$expected_file")"
    log "OUTPUT HEADER: $(head -n 1 "$expected_file" | tr -d '\r')"
    if (( rows == 0 )); then
        log "WARNING: OUTPUT STEP ${stage_no} hanya berisi header / tidak memiliki data row. Periksa input source, filter, join key, dan query di atas."
    fi
    show_progress "$((progress_percent + 5))" "${stage_name} selesai"
}

# ============================================================
# START
# ============================================================

log "============================================================"
log "START PROCESS: STP DETAIL EXPOSURE V1.0 - STEP 1 S.D. 17"
log "============================================================"
log "Parameter BACK_DATE   : ${BACK_DATE}"
log "Target Date           : ${TARGET_DATE}"
log "Selected Working Day  : ${selected_date}"
log "Processing Date       : ${tanggal}"
log "Home Directory        : ${HOME_DIR}"
log "Input Directory       : ${FOLDER_INPUT}"
log "Output Directory      : ${FOLDER_OUTPUT}"
log "Log File               : ${LOG_FILE}"
log "Input Snapshot        : ${SNAPSHOT}"
log "Input Portfolio       : ${PORTFOLIOSUMMARY}"
log "Input TCS              : ${TRADECONTRIBUTION}"

show_progress 0 "Memulai STP Detail Exposure"
CURRENT_STAGE="VALIDASI INPUT"

# ============================================================
# VALIDATE SOURCE FILES UNTUK STEP 1 S.D. 4
# ============================================================

show_progress 8 "Validasi file source Step 1-4"
for file in "$SNAPSHOT" "$PORTFOLIOSUMMARY" "$TRADECONTRIBUTION" "$TRADESUMMARY"; do
    [[ -s "$file" ]] || fail "File input tidak ditemukan/kosong: ${file}"
    log "INPUT FOUND: ${file} ($(du -h "$file" | awk '{print $1}'))"
    log_csv_detail "SOURCE VALIDATION" "$file"
done

# Validasi header minimum sesuai dokumen dan contoh file.
snapshot_header=$(head -n 1 "$SNAPSHOT" | tr -d '\r')
for col in id name valueDate; do
    [[ ",${snapshot_header}," == *",${col},"* ]] || fail "Kolom ${col} tidak ditemukan pada Snapshot header."
done
# ============================================================
# GET SNAPSHOT INFORMATION - mengikuti pola REQ01A
# ============================================================

CURRENT_STAGE="MEMBACA SNAPSHOT"
show_progress 15 "Membaca informasi Snapshot"
snapshotId=$(awk -F',' '$2=="KPEI EOD" {gsub(/\r/,"",$1); print $1; exit}' "$SNAPSHOT")
valueDate=$(awk -F',' '$2=="KPEI EOD" {gsub(/\r/,"",$5); print $5; exit}' "$SNAPSHOT")

[[ -n "$snapshotId" ]] || fail "Snapshot ID untuk KPEI EOD tidak ditemukan."
[[ -n "$valueDate" ]] || fail "Value Date untuk KPEI EOD tidak ditemukan."

log "Snapshot ID : ${snapshotId}"
log "Value Date  : ${valueDate}"

cd "$HOME_DIR" || fail "Tidak dapat mengakses HOME_DIR: ${HOME_DIR}"
log "Working Directory: $(pwd)"

# ============================================================
# STEP 1 - MEMBACA SNAPSHOT KPEI EOD (POLA REQ01)
# Snapshot dibaca langsung dari file input menggunakan awk.
# Tidak menjalankan query Paques CLI dan tidak membuat output Snapshot baru.
# ============================================================

CURRENT_STAGE="STEP 1: MEMBACA SNAPSHOT KPEI EOD"
show_progress 20 "Membaca Snapshot KPEI EOD"

snapshotId=$(awk -F',' '$2=="KPEI EOD" {gsub(/\\r/,"",$1); print $1; exit}' "$SNAPSHOT")
valueDate=$(awk -F',' '$2=="KPEI EOD" {gsub(/\\r/,"",$5); print $5; exit}' "$SNAPSHOT")

[[ -n "$snapshotId" ]] || fail "Snapshot ID untuk KPEI EOD tidak ditemukan."
[[ -n "$valueDate" ]] || fail "Value Date untuk KPEI EOD tidak ditemukan."

log "STEP 1: Snapshot dibaca langsung dari file input (mengikuti pola REQ01)."
log "Snapshot Input : ${SNAPSHOT}"
log_csv_detail "STEP 1 SNAPSHOT SOURCE" "$SNAPSHOT"
log "Snapshot ID    : ${snapshotId}"
log "Value Date     : ${valueDate}"

# ============================================================
# STEP 2 - PORTFOLIOSUMMARY EXPOSURE
# ============================================================

QUERY_STEP2="
SEARCH FROM CSV '${PORTFOLIOSUMMARY}' SEPARATOR ',' FIRST ROW AS HEADER INTO tmp_stpde_ps_${tanggal};

SELECT
    Snapshot_Id,
    portfolioId,
    baseDate,
    status,
    currency,
    excess,
    excessStatus,
    excessIndicator,
    excessPriority,
    peakUtilization,
    peakLimit,
    keyMarket,
    keyMember,
    keyPortfolioName,
    keyPortfolioType,
    keySettlementDay
FROM tmp_stpde_ps_${tanggal}
WHERE keyPortfolioType = 'Exposure'
  AND Snapshot_Id = '${snapshotId}'
INTO ${OUT_PSE_NAME};

DROP FROM tmp_stpde_ps_${tanggal};
"

log "STEP 2 INPUT FILE       : ${PORTFOLIOSUMMARY}"
log "STEP 2 FILTER            : keyPortfolioType = Exposure AND Snapshot_Id = ${snapshotId}"
log "STEP 2 OUTPUT FILE       : ${OUT_PSE}"
run_paques_stage 2 "PENARIKAN PORTFOLIOSUMMARY EXPOSURE" "$QUERY_STEP2" "$OUT_PSE" 30

# ============================================================
# STEP 3 - TRADECONTRIBUTIONSUMMARY
# Mengikuti pola REQ16: SEARCH file CSV lalu CORRELATE REFERENCE.
# Reference = TradeContributionSummary source.
# With      = PortfolioSummary source asli (bukan output Exposure Step 2).
# ============================================================

QUERY_STEP3="
SEARCH FROM CSV '${PORTFOLIOSUMMARY}' SEPARATOR ',' FIRST ROW AS HEADER INTO tmp_portfolio_summary_${tanggal};
SEARCH FROM CSV '${TRADECONTRIBUTION}' SEPARATOR ',' FIRST ROW AS HEADER INTO trade_contribution_summary_${tanggal};

SELECT *
FROM trade_contribution_summary_${tanggal}
WHERE Snapshot_Id = '${snapshotId}'
INTO stg_trade_contribution_summary_${tanggal};

SELECT *
FROM tmp_portfolio_summary_${tanggal}
WHERE Snapshot_Id = '${snapshotId}'
INTO stg_tmp_portfolio_summary_${tanggal};

COPY FROM stg_tmp_portfolio_summary_${tanggal} INTO stg_portfolio_summary_${tanggal};

CORRELATE REFERENCE stg_trade_contribution_summary_${tanggal}
ON (portfolioId)
WITH stg_tmp_portfolio_summary_${tanggal}
ON (portfolioId)
INTO ${OUT_TCS_NAME};

DROP FROM tmp_portfolio_summary_${tanggal};
DROP FROM trade_contribution_summary_${tanggal};
DROP FROM stg_trade_contribution_summary_${tanggal};
"

log "STEP 3 source TCS : ${TRADECONTRIBUTION}"
log "STEP 3 reference PortfolioSummary: ${PORTFOLIOSUMMARY} (source asli)"
log "STEP 3 output name: ${OUT_TCS_NAME}"
log "STEP 3 output CSV : ${OUT_TCS}"

log "STEP 3 INPUT FILE TCS   : ${TRADECONTRIBUTION}"
log "STEP 3 INPUT FILE REF   : ${PORTFOLIOSUMMARY}"
log "STEP 3 FILTER            : Snapshot_Id = ${snapshotId} on both sources"
log "STEP 3 CORRELATION       : portfolioId (TradeContributionSummary) = portfolioId (PortfolioSummary)"
log "STEP 3 OUTPUT FILE       : ${OUT_TCS}"
run_paques_stage 3 "PENARIKAN TRADECONTRIBUTIONSUMMARY" "$QUERY_STEP3" "$OUT_TCS" 55

# ============================================================
# STEP 4 - TRADESUMMARY EQUITY
# Menggunakan hasil Step 3 untuk memperoleh TradeID pada snapshot terpilih.
# TradeSummary juga difilter berdasarkan Snapshot_Id dan Market = EQUITY.
# TradeID dideduplikasi untuk meniru semantik IN pada SQL sumber.
# ============================================================

QUERY_STEP4="
SEARCH FROM CSV '${TRADESUMMARY}' SEPARATOR ',' FIRST ROW AS HEADER INTO tmp_tradesummary_${tanggal};
SEARCH FROM CSV '${OUT_TCS}' SEPARATOR ',' FIRST ROW AS HEADER INTO tmp_tcs_${tanggal};

SELECT *
FROM tmp_tradesummary_${tanggal}
WHERE Snapshot_Id = '${snapshotId}'
INTO stg_tradesummary_equity_${tanggal};

EXTRACT USING FORMULA = rexmatch(Market,'Equity') as Market_filter FROM stg_tradesummary_equity_${tanggal} INTO stg_filter_tradesummary_equity_${tanggal};
select * from stg_filter_tradesummary_equity_${tanggal} where Market_filter = true INTO stg_fix_tradesummary_equity_${tanggal};

CORRELATE REFERENCE stg_fix_tradesummary_equity_${tanggal}
ON (tradeId)
WITH tmp_tcs_${tanggal}
ON (A_tradeId)
INTO ${OUT_TSE_EQ_NAME};

DROP FROM tmp_tradesummary_${tanggal};
DROP FROM stg_filter_tradesummary_equity_${tanggal};
DROP FROM stg_fix_tradesummary_equity_${tanggal};
"

log "STEP 4 - DIAGNOSTIK INPUT"
log "STEP 4 source TCS          : ${OUT_TCS} (hasil Step 3)"
log "STEP 4 source TradeSummary : ${TRADESUMMARY}"
log "STEP 4 Snapshot ID         : ${snapshotId}"
log "STEP 4 output CSV          : ${OUT_TSE_EQ}"

# Catat header dan jumlah baris input untuk memudahkan pengecekan nama kolom
# serta memastikan input Step 3 tersedia sebelum Step 4 dijalankan.
if [[ -s "$TRADESUMMARY" ]]; then
    tradesummary_header=$(head -n 1 "$TRADESUMMARY" | tr -d '\\r')
    tradesummary_rows=$(( $(wc -l < "$TRADESUMMARY") - 1 ))
    log "STEP 4 TradeSummary header: ${tradesummary_header}"
    log "STEP 4 TradeSummary data rows: ${tradesummary_rows}"
else
    log "STEP 4 ERROR: TradeSummary source tidak ada atau kosong: ${TRADESUMMARY}"
fi

if [[ -s "$OUT_TCS" ]]; then
    tcs_header=$(head -n 1 "$OUT_TCS" | tr -d '\\r')
    tcs_rows=$(( $(wc -l < "$OUT_TCS") - 1 ))
    log "STEP 4 OUT_TCS header: ${tcs_header}"
    log "STEP 4 OUT_TCS data rows: ${tcs_rows}"
else
    log "STEP 4 ERROR: Output Step 3 tidak ada atau kosong: ${OUT_TCS}"
fi

log "STEP 4 query yang akan dikirim ke Paques:"
while IFS= read -r query_line; do
    log "PQL: ${query_line}"
done <<< "$QUERY_STEP4"

run_paques_stage 4 "PENARIKAN TRADESUMMARY EQUITY" "$QUERY_STEP4" "$OUT_TSE_EQ" 75

# ============================================================
# STEP 5 - TRADESUMMARY SBL
# Filter berdasarkan Snapshot_Id dan Market = SBL, lalu cocokkan
# tradeId dengan A_tradeId dari output Step 3.
# ============================================================

QUERY_STEP5="
SEARCH FROM CSV '${TRADESUMMARY}' SEPARATOR ',' FIRST ROW AS HEADER INTO tmp_tradesummary_sbl_${tanggal};
SEARCH FROM CSV '${OUT_TCS}' SEPARATOR ',' FIRST ROW AS HEADER INTO tmp_tcs_sbl_${tanggal};

SELECT *
FROM tmp_tradesummary_sbl_${tanggal}
WHERE Snapshot_Id = '${snapshotId}'
INTO stg_tradesummary_sbl_${tanggal};

EXTRACT USING FORMULA = rexmatch(Market,'SBL') as Market_filter FROM stg_tradesummary_sbl_${tanggal} INTO stg_filter_tradesummary_sbl_${tanggal};
select * from stg_filter_tradesummary_sbl_${tanggal} where Market_filter = true INTO stg_fix_tradesummary_sbl_${tanggal};

CORRELATE REFERENCE stg_fix_tradesummary_sbl_${tanggal}
ON (tradeId)
WITH tmp_tcs_sbl_${tanggal}
ON (A_tradeId)
INTO ${OUT_TSE_SBL_NAME};

DROP FROM tmp_tradesummary_sbl_${tanggal};
DROP FROM stg_filter_tradesummary_sbl_${tanggal};
DROP FROM stg_fix_tradesummary_sbl_${tanggal};
"

log "STEP 5 - DIAGNOSTIK INPUT"
log "STEP 5 source TCS          : ${OUT_TCS} (hasil Step 3)"
log "STEP 5 source TradeSummary : ${TRADESUMMARY}"
log "STEP 5 Snapshot ID         : ${snapshotId}"
log "STEP 5 output CSV          : ${OUT_TSE_SBL}"

if [[ -s "$TRADESUMMARY" ]]; then
    log "STEP 5 TradeSummary header: $(head -n 1 "$TRADESUMMARY" | tr -d '\\r')"
    log "STEP 5 TradeSummary data rows: $(( $(wc -l < "$TRADESUMMARY") - 1 ))"
else
    log "STEP 5 ERROR: TradeSummary source tidak ada atau kosong: ${TRADESUMMARY}"
fi

if [[ -s "$OUT_TCS" ]]; then
    log "STEP 5 OUT_TCS header: $(head -n 1 "$OUT_TCS" | tr -d '\\r')"
    log "STEP 5 OUT_TCS data rows: $(( $(wc -l < "$OUT_TCS") - 1 ))"
else
    log "STEP 5 ERROR: Output Step 3 tidak ada atau kosong: ${OUT_TCS}"
fi

run_paques_stage 5 "PENARIKAN TRADESUMMARY SBL" "$QUERY_STEP5" "$OUT_TSE_SBL" 85

# ============================================================
# STEP 6 - TRADESUMMARY SPAN (DERIVATIVE)
# Filter berdasarkan Snapshot_Id dan Market = Derivative, lalu cocokkan
# tradeId dengan A_tradeId dari output Step 3.
# ============================================================

QUERY_STEP6="
SEARCH FROM CSV '${TRADESUMMARY}' SEPARATOR ',' FIRST ROW AS HEADER INTO tmp_tradesummary_span_${tanggal};
SEARCH FROM CSV '${OUT_TCS}' SEPARATOR ',' FIRST ROW AS HEADER INTO tmp_tcs_span_${tanggal};

SELECT *
FROM tmp_tradesummary_span_${tanggal}
WHERE Snapshot_Id = '${snapshotId}'
INTO stg_tradesummary_span_${tanggal};

EXTRACT USING FORMULA = rexmatch(Market,'Derivative') as Market_filter FROM stg_tradesummary_span_${tanggal} INTO stg_filter_tradesummary_span_${tanggal};
select * from stg_filter_tradesummary_span_${tanggal} where Market_filter = true INTO stg_fix_tradesummary_span_${tanggal};

CORRELATE REFERENCE stg_fix_tradesummary_span_${tanggal}
ON (tradeId)
WITH tmp_tcs_span_${tanggal}
ON (A_tradeId)
INTO ${OUT_TSE_SPAN_NAME};

DROP FROM tmp_tradesummary_span_${tanggal};
DROP FROM stg_filter_tradesummary_span_${tanggal};
DROP FROM stg_fix_tradesummary_span_${tanggal};
"

log "STEP 6 - DIAGNOSTIK INPUT"
log "STEP 6 source TCS          : ${OUT_TCS} (hasil Step 3)"
log "STEP 6 source TradeSummary : ${TRADESUMMARY}"
log "STEP 6 Snapshot ID         : ${snapshotId}"
log "STEP 6 market              : Derivative"
log "STEP 6 output CSV          : ${OUT_TSE_SPAN}"

if [[ -s "$TRADESUMMARY" ]]; then
    log "STEP 6 TradeSummary header: $(head -n 1 "$TRADESUMMARY" | tr -d '\r')"
    log "STEP 6 TradeSummary data rows: $(( $(wc -l < "$TRADESUMMARY") - 1 ))"
else
    log "STEP 6 ERROR: TradeSummary source tidak ada atau kosong: ${TRADESUMMARY}"
fi

if [[ -s "$OUT_TCS" ]]; then
    log "STEP 6 OUT_TCS header: $(head -n 1 "$OUT_TCS" | tr -d '\r')"
    log "STEP 6 OUT_TCS data rows: $(( $(wc -l < "$OUT_TCS") - 1 ))"
else
    log "STEP 6 ERROR: Output Step 3 tidak ada atau kosong: ${OUT_TCS}"
fi

run_paques_stage 6 "PENARIKAN TRADESUMMARY SPAN" "$QUERY_STEP6" "$OUT_TSE_SPAN" 90

# ============================================================
# ============================================================
# STEP 7 - PORTFOLIOSUMMARY SPAN
# Menghubungkan PortfolioSummary ke Snapshot berdasarkan Snapshot_Id = id,
# memilih keyPortfolioName yang mengandung SPAN, dan tanggal snapshot.
# ============================================================

QUERY_STEP7="
SEARCH FROM CSV '${PORTFOLIOSUMMARY}' SEPARATOR ',' FIRST ROW AS HEADER INTO tmp_portfolio_summary_span_${tanggal};

EXTRACT USING FORMULA = rexmatch(keyPortfolioName,'SPAN') as keyPortfolioName_filter FROM tmp_portfolio_summary_span_${tanggal} INTO tmp_filter_portfolio_summary_span_${tanggal};
select * from tmp_filter_portfolio_summary_span_${tanggal} where keyPortfolioName_filter = true INTO tmp_fix_portfolio_summary_span_${tanggal};

SELECT
    Snapshot_Id,
    portfolioId,
    baseDate,
    status,
    currency,
    excess,
    excessStatus,
    excessIndicator,
    excessPriority,
    peakUtilization,
    peakLimit,
    keyMarket,
    keyMember,
    keyPortfolioName,
    keyPortfolioType,
    keySettlementDay
FROM tmp_fix_portfolio_summary_span_${tanggal}
INTO ${OUT_PSS_SPAN_NAME};

DROP FROM tmp_filter_portfolio_summary_span_${tanggal};
"

log "STEP 7 - DIAGNOSTIK INPUT"
log "STEP 7 PortfolioSummary source: ${PORTFOLIOSUMMARY}"
log "STEP 7 Snapshot source        : ${SNAPSHOT}"
log "STEP 7 date range             : ${selected_date} sampai ${selected_date}"
log "STEP 7 output CSV             : ${OUT_PSS_SPAN}"

run_paques_stage 7 "PENARIKAN PORTFOLIOSUMMARY SPAN" "$QUERY_STEP7" "$OUT_PSS_SPAN" 89

# ============================================================
# TRANSISI KE PEMBENTUKAN FACT - UNIT 1
# Unit 1 dibentuk dari output Step 2, 3, dan 4 yang sudah tersedia.
# ============================================================

log "============================================================"
log "STEP 1-7 SELESAI: seluruh output extract telah terbentuk."
log "PROSES DILANJUTKAN: pembentukan fact; tahap awal menyiapkan Unit 1."
log "============================================================"
show_progress 90 "Step 1-7 selesai; menyiapkan Unit 1"

QUERY_UNIT1="
SEARCH FROM CSV '${OUT_PSE}' SEPARATOR ',' FIRST ROW AS HEADER INTO tmp_unit1_pse_${tanggal};
SEARCH FROM CSV '${OUT_TCS}' SEPARATOR ',' FIRST ROW AS HEADER INTO tmp_unit1_tcs_${tanggal};
SEARCH FROM CSV '${OUT_TSE_EQ}' SEPARATOR ',' FIRST ROW AS HEADER INTO tmp_unit1_tse_eq_${tanggal};

CORRELATE REFERENCE tmp_unit1_pse_${tanggal} ON (Snapshot_Id,portfolioId)
WITH tmp_unit1_tcs_${tanggal} ON (A_Snapshot_Id,A_portfolioId)
INTO stg_unit1_pse_tcs_${tanggal};

select A_Snapshot_Id as Snapshot_Id, A_portfolioId as portfolioId, A_baseDate as keyTime, A_keyPortfolioName as keyPortfolioName,
      B_A_tradeId as tradeId, B_A_contribution as Amount from stg_unit1_pse_tcs_${tanggal} INTO stg_unit1_pse_tcs_join1${tanggal};

CORRELATE REFERENCE stg_unit1_pse_tcs_join1${tanggal} ON (Snapshot_Id, tradeId)
WITH tmp_unit1_tse_eq_${tanggal} ON (A_Snapshot_Id, A_tradeId)
INTO stg_unit1_joined_${tanggal};

SELECT A_Snapshot_Id as Snapshot_Id, A_portfolioId as portfolioId, A_keyTime as keyTime, A_keyPortfolioName as keyPortfolioName,
  A_tradeId as tradeId, A_Amount as Amount, B_A_Units as units, B_A_TradeDate as keyTradeDate, 
  B_A_SettlementDate as keySettlementDate, B_A_ClearingMember as keyMember, B_A_Account as keyAccount, B_A_Counterparty as Counterparty,
  B_A_Product as Product, B_A_Market as KeyMarket, B_A_BuySell as BuySell, B_A_IMModel as IMModel
FROM stg_unit1_joined_${tanggal}
INTO ${OUT_UNIT1_NAME};

DROP FROM tmp_unit1_pse_${tanggal};
DROP FROM stg_unit1_pse_tcs_join1${tanggal};
"

run_paques_stage 8 "PEMBENTUKAN STG UNIT 1" "$QUERY_UNIT1" "$OUT_UNIT1" 91

log "UNIT 1 terbentuk: ${OUT_UNIT1}"

# ============================================================
# STEP 9 - PEMBENTUKAN STAGING PortfolioSummary_Exposure_EQ
# Pivot mengikuti pola PQL REQ01 Razor: EXTRACT CASE lalu AGGREGATE.
# ============================================================

QUERY_STG_PORTFOLIO_EXPOSURE_EQ="
SEARCH FROM CSV '${OUT_UNIT1}' SEPARATOR ',' FIRST ROW AS HEADER
INTO tmp_pse_eq_${tanggal};

EXTRACT USING FORMULA =
    CASE WHEN keyPortfolioName = 'Initial Margin - VaR Model'
        THEN CAST(Amount AS FLOAT64) ELSE 0 END AS InitialMarginVaRModel,
    CASE WHEN keyPortfolioName = 'Initial Margin - Alt VaR Model'
        THEN CAST(Amount AS FLOAT64) ELSE 0 END AS InitialMarginAltVaRModel,
    CASE WHEN keyPortfolioName = 'Initial Margin - Factor Model'
        THEN CAST(Amount AS FLOAT64) ELSE 0 END AS InitialMarginFactorModel,
    CASE WHEN keyPortfolioName = 'Variation Margin'
        THEN CAST(Amount AS FLOAT64) ELSE 0 END AS VariationMargin,
    CASE WHEN keyPortfolioName = 'Mark to Market'
        THEN CAST(Amount AS FLOAT64) ELSE 0 END AS MarktoMarket,
    CASE WHEN keyPortfolioName = 'Net Settlement Position'
        THEN CAST(Amount AS FLOAT64) ELSE 0 END AS NetSettlementPosition
FROM tmp_pse_eq_${tanggal}
INTO tmp_pse_eq_pivot_${tanggal};

select * from tmp_pse_eq_pivot_${tanggal} WHERE SUBSTRING(keyMember, 1, 2) <> 'UN' INTO tmp_pse_eq_filtered_${tanggal};

AGGREGATE
    MAX(Snapshot_Id),
    SUM(InitialMarginVaRModel),
    SUM(InitialMarginAltVaRModel),
    SUM(InitialMarginFactorModel),
    SUM(VariationMargin),
    SUM(MarktoMarket),
    SUM(NetSettlementPosition)
AS
    Snapshot_Id,
    InitialMarginVaRModel,
    InitialMarginAltVaRModel,
    InitialMarginFactorModel,
    VariationMargin,
    MarktoMarket,
    NetSettlementPosition
BY
    tradeId,
    portfolioId,
    keyTime,
    keyTradeDate,
    keySettlementDate,
    keyMember,
    keyAccount,
    Product,
    KeyMarket,
    BuySell,
    Counterparty,
    IMModel
FROM tmp_pse_eq_filtered_${tanggal}
INTO ${OUT_STG_PORTFOLIO_EXPOSURE_EQ_NAME};

"

log "STEP 9 date range: ${PSE_EQ_DATE_FROM} sampai ${PSE_EQ_DATE_TO}"
log "STEP 9 output CSV: ${OUT_STG_PORTFOLIO_EXPOSURE_EQ}"
run_paques_stage 9 "PEMBENTUKAN STAGING PortfolioSummary_Exposure_EQ" "$QUERY_STG_PORTFOLIO_EXPOSURE_EQ" "$OUT_STG_PORTFOLIO_EXPOSURE_EQ" 94

log "Staging PortfolioSummary_Exposure_EQ terbentuk. Dilanjutkan ke merge dengan Unit1."

# ============================================================
# STEP 10 - LEFT JOIN STAGING PSE EQ DENGAN UNIT 1
# Join keys: Snapshot_Id, tradeId, portfolioId.
# Kiri/reference = staging PSE EQ; kanan/with = Unit1.
# Semua kolom staging PSE EQ dikeluarkan; units dari Unit1 menjadi kolom terakhir.
# Baris staging tetap dipertahankan meskipun tidak ada pasangan di Unit1.
# ============================================================

QUERY_MERGE_UNIT1_PSE_EQ="
SEARCH FROM CSV '${OUT_STG_PORTFOLIO_EXPOSURE_EQ}' SEPARATOR ',' FIRST ROW AS HEADER INTO tmp_merge_pse_eq_${tanggal};
SEARCH FROM CSV '${OUT_UNIT1}' SEPARATOR ',' FIRST ROW AS HEADER INTO tmp_merge_unit1_${tanggal};

# Samakan tipe Snapshot_Id pada kedua sisi join.
EXTRACT USING FORMULA = CAST(Snapshot_Id AS float) as Snapshot_Id_cast FROM tmp_merge_pse_eq_${tanggal} INTO tmp_cast_merge_pse_eq_${tanggal};
EXTRACT USING FORMULA = CAST(Snapshot_Id AS float) as Snapshot_Id_cast FROM tmp_merge_unit1_${tanggal} INTO tmp_cast_merge_unit1_${tanggal};

CORRELATE REFERENCE tmp_cast_merge_pse_eq_${tanggal}
ON (Snapshot_Id_cast, tradeId, portfolioId)
WITH tmp_cast_merge_unit1_${tanggal}
ON (Snapshot_Id_cast, tradeId, portfolioId)
INTO tmp_corr_merge_pse_eq_${tanggal};

# Seluruh kolom staging PSE EQ, lalu units dari Unit1 sebagai kolom terakhir.
SELECT
    A_Snapshot_Id as Snapshot_Id,
    A_tradeId as tradeId,
    A_portfolioId as portfolioId,
    A_keyTime as keyTime,
    A_keyTradeDate as keyTradeDate,
    A_keySettlementDate as keySettlementDate,
    A_keyMember as keyMember,
    A_keyAccount as keyAccount,
    A_Product as Product,
    A_KeyMarket as KeyMarket,
    A_BuySell as BuySell,
    A_Counterparty as Counterparty,
    A_IMModel as IMModel,
    A_InitialMarginVaRModel as InitialMarginVaRModel,
    A_InitialMarginAltVaRModel as InitialMarginAltVaRModel,
    A_InitialMarginFactorModel as InitialMarginFactorModel,
    A_VariationMargin as VariationMargin,
    A_MarktoMarket as MarktoMarket,
    A_NetSettlementPosition as NetSettlementPosition,
    B_units as units
FROM tmp_corr_merge_pse_eq_${tanggal}
INTO ${OUT_MERGE_UNIT1_PSE_EQ_NAME};

DROP FROM tmp_cast_merge_pse_eq_${tanggal};
"

log "STEP 10 LEFT JOIN keys: Snapshot_Id, tradeId, portfolioId"
log "STEP 10 left/reference: ${OUT_STG_PORTFOLIO_EXPOSURE_EQ}"
log "STEP 10 right/with: ${OUT_UNIT1}; selected Unit1 field: units (last output column)"
log "STEP 10 output CSV: ${OUT_MERGE_UNIT1_PSE_EQ}"
run_paques_stage 10 "LEFT JOIN STAGING PSE EQ DENGAN UNIT 1" "$QUERY_MERGE_UNIT1_PSE_EQ" "$OUT_MERGE_UNIT1_PSE_EQ" 96

log "Left join staging PSE EQ dengan Unit1 selesai: ${OUT_MERGE_UNIT1_PSE_EQ}"


# ============================================================
# STEP 11 - PEMBENTUKAN UNIT 1 DARI TRADE SUMMARY SBL
# ============================================================

QUERY_UNIT1_SBL="
SEARCH FROM CSV '${OUT_PSE}' SEPARATOR ',' FIRST ROW AS HEADER INTO tmp_unit1_sbl_pse_${tanggal};
SEARCH FROM CSV '${OUT_TCS}' SEPARATOR ',' FIRST ROW AS HEADER INTO tmp_unit1_sbl_tcs_${tanggal};
SEARCH FROM CSV '${OUT_TSE_SBL}' SEPARATOR ',' FIRST ROW AS HEADER INTO tmp_unit1_sbl_tse_${tanggal};

CORRELATE REFERENCE tmp_unit1_sbl_pse_${tanggal} ON (Snapshot_Id,portfolioId)
WITH tmp_unit1_sbl_tcs_${tanggal} ON (A_Snapshot_Id,A_portfolioId)
INTO stg_unit1_sbl_pse_tcs_${tanggal};

SELECT A_Snapshot_Id as Snapshot_Id, A_portfolioId as portfolioId, A_baseDate as keyTime, A_keyPortfolioName as keyPortfolioName,
       B_A_tradeId as tradeId, B_A_contribution as Amount
FROM stg_unit1_sbl_pse_tcs_${tanggal}
INTO stg_unit1_sbl_pse_tcs_join1_${tanggal};

CORRELATE REFERENCE stg_unit1_sbl_pse_tcs_join1_${tanggal} ON (Snapshot_Id, tradeId)
WITH tmp_unit1_sbl_tse_${tanggal} ON (A_Snapshot_Id, A_tradeId)
INTO stg_unit1_sbl_joined_${tanggal};

SELECT A_Snapshot_Id as Snapshot_Id, A_portfolioId as portfolioId, A_keyTime as keyTime, A_keyPortfolioName as keyPortfolioName,
       A_tradeId as tradeId, A_Amount as Amount, B_A_Units as units, B_A_TradeDate as keyTradeDate,
       B_A_SettlementDate as keySettlementDate, B_A_ClearingMember as keyMember, B_A_Account as keyAccount,
       B_A_Counterparty as Counterparty, B_A_Product as Product, B_A_Market as KeyMarket,
       B_A_BuySell as BuySell, B_A_IMModel as IMModel
FROM stg_unit1_sbl_joined_${tanggal}
INTO ${OUT_UNIT1_SBL_NAME};

DROP FROM tmp_unit1_sbl_pse_${tanggal};
DROP FROM stg_unit1_sbl_pse_tcs_join1_${tanggal};
"

log "STEP 11 source TradeSummary SBL: ${OUT_TSE_SBL}"
log "STEP 11 output Unit 1 SBL: ${OUT_UNIT1_SBL}"
run_paques_stage 11 "PEMBENTUKAN UNIT 1 DARI TRADE SUMMARY SBL" "$QUERY_UNIT1_SBL" "$OUT_UNIT1_SBL" 97

log "Unit 1 SBL terbentuk: ${OUT_UNIT1_SBL}"

# ============================================================
# STEP 12 - PEMBENTUKAN STG RZPortfolioSummary_Exposure
# Pivot Amount berdasarkan keyPortfolioName dari Unit 1 SBL.
# ============================================================

QUERY_STG_RZ_PORTFOLIO_EXPOSURE="
SEARCH FROM CSV '${OUT_UNIT1_SBL}' SEPARATOR ',' FIRST ROW AS HEADER
INTO tmp_pse_sbl_${tanggal};

EXTRACT USING FORMULA =
    CASE WHEN keyPortfolioName = 'Initial Margin - VaR Model'
        THEN CAST(Amount AS FLOAT64) ELSE 0 END AS InitialMarginVaRModel,
    CASE WHEN keyPortfolioName = 'Initial Margin - Alt VaR Model'
        THEN CAST(Amount AS FLOAT64) ELSE 0 END AS InitialMarginAltVaRModel,
    CASE WHEN keyPortfolioName = 'Initial Margin - Factor Model'
        THEN CAST(Amount AS FLOAT64) ELSE 0 END AS InitialMarginFactorModel,
    CASE WHEN keyPortfolioName = 'Variation Margin'
        THEN CAST(Amount AS FLOAT64) ELSE 0 END AS VariationMargin,
    CASE WHEN keyPortfolioName = 'Mark to Market'
        THEN CAST(Amount AS FLOAT64) ELSE 0 END AS MarktoMarket,
    CASE WHEN keyPortfolioName = 'Net Settlement Position'
        THEN CAST(Amount AS FLOAT64) ELSE 0 END AS NetSettlementPosition
FROM tmp_pse_sbl_${tanggal}
INTO tmp_pse_sbl_pivot_${tanggal};

SELECT *
FROM tmp_pse_sbl_pivot_${tanggal}
WHERE SUBSTRING(keyMember, 1, 2) <> 'UN'
INTO tmp_pse_sbl_filtered_${tanggal};

AGGREGATE
    MAX(Snapshot_Id),
    SUM(InitialMarginVaRModel),
    SUM(InitialMarginAltVaRModel),
    SUM(InitialMarginFactorModel),
    SUM(VariationMargin),
    SUM(MarktoMarket),
    SUM(NetSettlementPosition)
AS
    Snapshot_Id,
    InitialMarginVaRModel,
    InitialMarginAltVaRModel,
    InitialMarginFactorModel,
    VariationMargin,
    MarktoMarket,
    NetSettlementPosition
BY
    tradeId,
    portfolioId,
    keyTime,
    keyTradeDate,
    keySettlementDate,
    keyMember,
    keyAccount,
    Product,
    KeyMarket,
    BuySell,
    Counterparty,
    IMModel
FROM tmp_pse_sbl_filtered_${tanggal}
INTO ${OUT_STG_RZ_PORTFOLIO_EXPOSURE_NAME};

DROP FROM tmp_pse_sbl_pivot_${tanggal};
"

log "STEP 12 source Unit 1 SBL: ${OUT_UNIT1_SBL}"
log "STEP 12 output CSV: ${OUT_STG_RZ_PORTFOLIO_EXPOSURE}"
run_paques_stage 12 "PEMBENTUKAN STG RZPortfolioSummary_Exposure" "$QUERY_STG_RZ_PORTFOLIO_EXPOSURE" "$OUT_STG_RZ_PORTFOLIO_EXPOSURE" 98

log "Staging STG RZPortfolioSummary_Exposure terbentuk: ${OUT_STG_RZ_PORTFOLIO_EXPOSURE}"

# ============================================================
# STEP 13 - LEFT JOIN STG RZ PORTFOLIO EXPOSURE DENGAN UNIT 1 SBL
# Join keys: Snapshot_Id, tradeId, portfolioId.
# Reference = staging exposure; With = Unit 1 SBL.
# Mempertahankan seluruh baris staging dan menambahkan units dari Unit 1 SBL.
# ============================================================

QUERY_MERGE_UNIT1_SBL_RZ="
SEARCH FROM CSV '${OUT_STG_RZ_PORTFOLIO_EXPOSURE}' SEPARATOR ',' FIRST ROW AS HEADER INTO tmp_merge_rz_sbl_${tanggal};
SEARCH FROM CSV '${OUT_UNIT1_SBL}' SEPARATOR ',' FIRST ROW AS HEADER INTO tmp_merge_unit1_sbl_${tanggal};

# Samakan tipe Snapshot_Id pada kedua sisi join.
EXTRACT USING FORMULA = CAST(Snapshot_Id AS float) as Snapshot_Id_cast FROM tmp_merge_rz_sbl_${tanggal} INTO tmp_cast_merge_rz_sbl_${tanggal};
EXTRACT USING FORMULA = CAST(Snapshot_Id AS float) as Snapshot_Id_cast FROM tmp_merge_unit1_sbl_${tanggal} INTO tmp_cast_merge_unit1_sbl_${tanggal};

CORRELATE REFERENCE tmp_cast_merge_rz_sbl_${tanggal}
ON (Snapshot_Id_cast, tradeId, portfolioId)
WITH tmp_cast_merge_unit1_sbl_${tanggal}
ON (Snapshot_Id_cast, tradeId, portfolioId)
INTO tmp_corr_merge_rz_sbl_${tanggal};

SELECT
    A_Snapshot_Id as Snapshot_Id,
    A_tradeId as tradeId,
    A_portfolioId as portfolioId,
    A_keyTime as keyTime,
    A_keyTradeDate as keyTradeDate,
    A_keySettlementDate as keySettlementDate,
    A_keyMember as keyMember,
    A_keyAccount as keyAccount,
    A_Product as Product,
    A_KeyMarket as KeyMarket,
    A_BuySell as BuySell,
    A_Counterparty as Counterparty,
    A_IMModel as IMModel,
    A_InitialMarginVaRModel as InitialMarginVaRModel,
    A_InitialMarginAltVaRModel as InitialMarginAltVaRModel,
    A_InitialMarginFactorModel as InitialMarginFactorModel,
    A_VariationMargin as VariationMargin,
    A_MarktoMarket as MarktoMarket,
    A_NetSettlementPosition as NetSettlementPosition,
    B_units as units
FROM tmp_corr_merge_rz_sbl_${tanggal}
INTO ${OUT_MERGE_UNIT1_SBL_RZ_NAME};

DROP FROM tmp_cast_merge_rz_sbl_${tanggal};
"

log "STEP 13 LEFT JOIN keys: Snapshot_Id, tradeId, portfolioId"
log "STEP 13 left/reference: ${OUT_STG_RZ_PORTFOLIO_EXPOSURE}"
log "STEP 13 right/with: ${OUT_UNIT1_SBL}; selected Unit1 SBL field: units (last output column)"
log "STEP 13 output CSV: ${OUT_MERGE_UNIT1_SBL_RZ}"
run_paques_stage 13 "LEFT JOIN STG RZ PORTFOLIO EXPOSURE DENGAN UNIT 1 SBL" "$QUERY_MERGE_UNIT1_SBL_RZ" "$OUT_MERGE_UNIT1_SBL_RZ" 99

log "Left join staging RZ exposure dengan Unit 1 SBL selesai: ${OUT_MERGE_UNIT1_SBL_RZ}"




# ============================================================
# STEP 14 - PEMBENTUKAN UNIT 2 (SPAN)
# Pola proses mengikuti pembentukan Unit 1:
# 1. PSE INNER JOIN TCS berdasarkan Snapshot_Id dan portfolioId.
# 2. Hasilnya diproyeksikan menjadi baris trade.
# 3. Baris trade INNER JOIN TradeSummary_SPAN berdasarkan Snapshot_Id/tradeId.
# 4. Hasilnya LEFT JOIN PortfolioSummary_SPAN untuk mengambil peakUtilization.
# ============================================================

QUERY_UNIT2="
SEARCH FROM CSV '${OUT_PSE}' SEPARATOR ',' FIRST ROW AS HEADER INTO tmp_unit2_pse_${tanggal};
SEARCH FROM CSV '${OUT_TCS}' SEPARATOR ',' FIRST ROW AS HEADER INTO tmp_unit2_tcs_${tanggal};
SEARCH FROM CSV '${OUT_TSE_SPAN}' SEPARATOR ',' FIRST ROW AS HEADER INTO tmp_unit2_tse_span_${tanggal};
SEARCH FROM CSV '${OUT_PSS_SPAN}' SEPARATOR ',' FIRST ROW AS HEADER INTO tmp_unit2_pss_span_${tanggal};

CORRELATE REFERENCE tmp_unit2_pse_${tanggal}
ON (Snapshot_Id,portfolioId)
WITH tmp_unit2_tcs_${tanggal}
ON (A_Snapshot_Id,A_portfolioId)
INTO stg_unit2_pse_tcs_${tanggal};

SELECT A_Snapshot_Id as Snapshot_Id,
       A_portfolioId as portfolioId,
       A_baseDate as keyTime,
       A_keyPortfolioName as keyPortfolioName,
       B_A_tradeId as tradeId,
       B_A_contribution as Amount
FROM stg_unit2_pse_tcs_${tanggal}
INTO stg_unit2_pse_tcs_trade_${tanggal};

CORRELATE REFERENCE stg_unit2_pse_tcs_trade_${tanggal}
ON (Snapshot_Id,tradeId)
WITH tmp_unit2_tse_span_${tanggal}
ON (A_Snapshot_Id,A_tradeId)
INTO stg_unit2_joined_tse_span_${tanggal};

SELECT A_Snapshot_Id as Snapshot_Id, A_portfolioId as portfolioId, A_keyTime as keyTime, A_keyPortfolioName as keyPortfolioName,
       A_tradeId as tradeId, A_Amount as Amount, B_A_Units as units, B_A_TradeDate as keyTradeDate,
       B_A_SettlementDate as keySettlementDate, B_A_ClearingMember as keyMember, B_A_Account as keyAccount,
       B_A_Counterparty as Counterparty, B_A_Product as Product, B_A_Market as KeyMarket,
       B_A_BuySell as BuySell, B_A_IMModel as IMModel
FROM stg_unit2_joined_tse_span_${tanggal}
INTO stg_unit2_joined_tse_span_join_${tanggal};


CORRELATE REFERENCE stg_unit2_joined_tse_span_join_${tanggal}
ON (Snapshot_Id,portfolioId)
WITH tmp_unit2_pss_span_${tanggal}
ON (Snapshot_Id,portfolioId)
INTO stg_unit2_joined_pss_span_${tanggal};

select A_Snapshot_Id as Snapshot_Id,
       A_portfolioId as portfolioId,
       A_keyTime as keyTime,
       A_keyPortfolioName as keyPortfolioName,
       A_tradeId as tradeId,
       A_Amount as Amount,
       A_units as units,
       A_keyTradeDate as keyTradeDate,
       A_keySettlementDate as keySettlementDate,
       A_keyMember as keyMember,
       A_keyAccount as keyAccount,
       A_Counterparty as Counterparty,
       A_Product as Product,
       A_KeyMarket as KeyMarket,
       A_BuySell as BuySell,
       A_IMModel as IMModel,
       B_Snapshot_Id as B_Snapshot_Id,
       B_peakUtilization as peakUtilization 
from stg_unit2_joined_pss_span_${tanggal} into ${OUT_UNIT2_NAME};

DROP FROM tmp_unit2_pse_${tanggal};
DROP FROM stg_unit2_pse_tcs_trade_${tanggal};
DROP FROM stg_unit2_joined_tse_span_join_${tanggal};
"

log "STEP 14 - DIAGNOSTIK INPUT"
log "STEP 14 source PSE       : ${OUT_PSE} (hasil Step 2)"
log "STEP 14 source TCS       : ${OUT_TCS} (hasil Step 3)"
log "STEP 14 source TSE SPAN : ${OUT_TSE_SPAN} (hasil Step 6)"
log "STEP 14 source PSS SPAN : ${OUT_PSS_SPAN} (hasil Step 7)"
log "STEP 14 Snapshot ID     : ${snapshotId}"
log "STEP 14 output Unit 2    : ${OUT_UNIT2}"

for input_file in "$OUT_PSE" "$OUT_TCS" "$OUT_TSE_SPAN" "$OUT_PSS_SPAN"; do
    if [[ -s "$input_file" ]]; then
        input_header=$(head -n 1 "$input_file" | tr -d '\r')
        input_rows=$(( $(wc -l < "$input_file") - 1 ))
        log "STEP 14 INPUT: $(basename "$input_file") | rows=${input_rows} | header=${input_header}"
    else
        fail "STEP 14 input tidak ditemukan/kosong: ${input_file}"
    fi
done

log "STEP 14 query yang akan dikirim ke Paques:"
while IFS= read -r query_line; do
    log "PQL: ${query_line}"
done <<< "$QUERY_UNIT2"

run_paques_stage 14 "PEMBENTUKAN UNIT 2 SPAN" "$QUERY_UNIT2" "$OUT_UNIT2" 99
log "STEP 14 STATUS: SUCCESS"

# ============================================================
# STEP 15 - PEMBENTUKAN STG RZPortfolioSummary_Exposure SPAN
# Sumber: Unit 2 (hasil Step 14).
# Nilai exposure memakai peakUtilization untuk portfolio SPAN;
# selain itu memakai Amount. Pivot lalu agregasi per detail trade.
# ============================================================

QUERY_STG_RZ_PORTFOLIO_EXPOSURE_SPAN="
SEARCH FROM CSV '${OUT_UNIT2}' SEPARATOR ',' FIRST ROW AS HEADER
INTO tmp_unit2_span_${tanggal};

EXTRACT USING FORMULA = rexmatch(keyPortfolioName,'SPAN') as keyPortfolioName_filter
FROM tmp_unit2_span_${tanggal}
INTO tmp_unit2_span_flag_${tanggal};

EXTRACT USING FORMULA =
    CASE WHEN keyPortfolioName = 'Initial Margin - VaR Model'
        THEN CAST(Amount AS FLOAT64) ELSE 0 END AS InitialMarginVaRModel,
    CASE WHEN keyPortfolioName = 'Initial Margin - Alt VaR Model'
        THEN CAST(Amount AS FLOAT64) ELSE 0 END AS InitialMarginAltVaRModel,
    CASE WHEN keyPortfolioName = 'Initial Margin - Factor Model'
        THEN CAST(Amount AS FLOAT64) ELSE 0 END AS InitialMarginFactorModel,
    CASE WHEN keyPortfolioName = 'Variation Margin'
        THEN CAST(Amount AS FLOAT64) ELSE 0 END AS VariationMargin,
    CASE WHEN keyPortfolioName = 'Mark to Market'
        THEN CAST(Amount AS FLOAT64) ELSE 0 END AS MarktoMarket,
    CASE WHEN keyPortfolioName = 'Net Settlement Position'
        THEN CAST(Amount AS FLOAT64) ELSE 0 END AS NetSettlementPosition,
    CASE WHEN keyPortfolioName_filter = true
        THEN CAST(peakUtilization AS FLOAT64) ELSE CAST(Amount AS FLOAT64) END AS AmountForAggregate,
    CASE WHEN keyPortfolioName = 'Initial Margin - SPAN1'
        THEN CASE WHEN keyPortfolioName_filter = true
            THEN CAST(peakUtilization AS FLOAT64) ELSE CAST(Amount AS FLOAT64) END
        ELSE 0 END AS InitialMarginSPAN1
FROM tmp_unit2_span_flag_${tanggal}
INTO tmp_unit2_span_amount_${tanggal};

SELECT *
FROM tmp_unit2_span_amount_${tanggal}
WHERE SUBSTRING(keyMember, 1, 2) <> 'UN'
  AND keyTime >= '${SPAN_DATE_FROM}'
  AND keyTime <= '${SPAN_DATE_TO}'
INTO tmp_unit2_span_filtered_${tanggal};

AGGREGATE
    MAX(Snapshot_Id),
    SUM(InitialMarginVaRModel),
    SUM(InitialMarginAltVaRModel),
    SUM(InitialMarginFactorModel),
    SUM(VariationMargin),
    SUM(MarktoMarket),
    SUM(NetSettlementPosition),
    SUM(InitialMarginSPAN1)
AS
    Snapshot_Id,
    InitialMarginVaRModel,
    InitialMarginAltVaRModel,
    InitialMarginFactorModel,
    VariationMargin,
    MarktoMarket,
    NetSettlementPosition,
    InitialMarginSPAN1
BY
    tradeId,
    portfolioId,
    keyTime,
    keyTradeDate,
    keySettlementDate,
    keyMember,
    keyAccount,
    Product,
    KeyMarket,
    BuySell,
    Counterparty,
    IMModel
FROM tmp_unit2_span_filtered_${tanggal}
INTO ${OUT_STG_RZ_PORTFOLIO_EXPOSURE_SPAN_NAME};
DROP FROM tmp_unit2_span_amount_${tanggal};
"

log "STEP 15 source Unit 2: ${OUT_UNIT2}"
log "STEP 15 date range: ${SPAN_DATE_FROM} sampai ${SPAN_DATE_TO}"
log "STEP 15 pengecualian keyMember prefix: UN"
log "STEP 15 output CSV: ${OUT_STG_RZ_PORTFOLIO_EXPOSURE_SPAN}"
run_paques_stage 15 "PEMBENTUKAN STG RZPortfolioSummary_Exposure SPAN" "$QUERY_STG_RZ_PORTFOLIO_EXPOSURE_SPAN" "$OUT_STG_RZ_PORTFOLIO_EXPOSURE_SPAN" 99
log "STEP 15 STATUS: SUCCESS"

# ============================================================
# STEP 16 - MERGE STG RZPortfolioSummary_Exposure SPAN DENGAN UNIT 2
# Mengikuti pola Step 10: staging SPAN sebagai sisi kiri/reference,
# Unit 2 sebagai sisi kanan/with. Ambil units dari Unit 2.
# Join keys: Snapshot_Id, tradeId, portfolioId.
# Seluruh kolom hasil staging dipertahankan; units ditambahkan di akhir.
# ============================================================

QUERY_MERGE_UNIT2_SPAN="
SEARCH FROM CSV '${OUT_STG_RZ_PORTFOLIO_EXPOSURE_SPAN}' SEPARATOR ',' FIRST ROW AS HEADER INTO tmp_merge_stg_span_${tanggal};
SEARCH FROM CSV '${OUT_UNIT2}' SEPARATOR ',' FIRST ROW AS HEADER INTO tmp_merge_unit2_span_${tanggal};

# Samakan tipe Snapshot_Id pada kedua sisi join, mengikuti Step 10.
EXTRACT USING FORMULA = CAST(Snapshot_Id AS float) as Snapshot_Id_cast FROM tmp_merge_stg_span_${tanggal} INTO tmp_cast_merge_stg_span_${tanggal};
EXTRACT USING FORMULA = CAST(Snapshot_Id AS float) as Snapshot_Id_cast FROM tmp_merge_unit2_span_${tanggal} INTO tmp_cast_merge_unit2_span_${tanggal};

CORRELATE REFERENCE tmp_cast_merge_stg_span_${tanggal}
ON (Snapshot_Id_cast, tradeId, portfolioId)
WITH tmp_cast_merge_unit2_span_${tanggal}
ON (Snapshot_Id_cast, tradeId, portfolioId)
INTO tmp_corr_merge_unit2_span_${tanggal};

# Seluruh kolom staging SPAN, lalu units dari Unit 2 sebagai kolom terakhir.
SELECT
    A_Snapshot_Id as Snapshot_Id,
    A_tradeId as tradeId,
    A_portfolioId as portfolioId,
    A_keyTime as keyTime,
    A_keyTradeDate as keyTradeDate,
    A_keySettlementDate as keySettlementDate,
    A_keyMember as keyMember,
    A_keyAccount as keyAccount,
    A_Product as Product,
    A_KeyMarket as KeyMarket,
    A_BuySell as BuySell,
    A_Counterparty as Counterparty,
    A_IMModel as IMModel,
    A_InitialMarginVaRModel as InitialMarginVaRModel,
    A_InitialMarginAltVaRModel as InitialMarginAltVaRModel,
    A_InitialMarginFactorModel as InitialMarginFactorModel,
    A_VariationMargin as VariationMargin,
    A_MarktoMarket as MarktoMarket,
    A_NetSettlementPosition as NetSettlementPosition,
    A_InitialMarginSPAN1 as InitialMarginSPAN1,
    B_units as units
FROM tmp_corr_merge_unit2_span_${tanggal}
INTO ${OUT_MERGE_UNIT2_SPAN_NAME};

DROP FROM tmp_cast_merge_stg_span_${tanggal};
"

log "STEP 16 LEFT JOIN keys: Snapshot_Id, tradeId, portfolioId"
log "STEP 16 left/reference: ${OUT_STG_RZ_PORTFOLIO_EXPOSURE_SPAN}"
log "STEP 16 right/with: ${OUT_UNIT2}; selected Unit2 field: units (last output column)"
log "STEP 16 output CSV: ${OUT_MERGE_UNIT2_SPAN}"
run_paques_stage 16 "LEFT JOIN STAGING SPAN DENGAN UNIT 2" "$QUERY_MERGE_UNIT2_SPAN" "$OUT_MERGE_UNIT2_SPAN" 99
log "STEP 16 STATUS: SUCCESS"

# ============================================================
# STEP 17 - UNION ALL HASIL MERGE EQ, SBL, DAN SPAN
# Menggabungkan tiga output merge dengan susunan kolom yang sama.
# Kolom khusus yang tidak ada pada ketiga output tidak ditambahkan.
# ============================================================

QUERY_UNION_ALL="
SEARCH FROM CSV '${OUT_MERGE_UNIT1_PSE_EQ}' SEPARATOR ',' FIRST ROW AS HEADER INTO tmp_union_eq_${tanggal};
SEARCH FROM CSV '${OUT_MERGE_UNIT1_SBL_RZ}' SEPARATOR ',' FIRST ROW AS HEADER INTO tmp_union_sbl_${tanggal};
SEARCH FROM CSV '${OUT_MERGE_UNIT2_SPAN}' SEPARATOR ',' FIRST ROW AS HEADER INTO tmp_union_span_${tanggal};

SELECT
    Snapshot_Id, tradeId, portfolioId, keyTime, keyTradeDate, keySettlementDate,
    keyMember, keyAccount, Product, KeyMarket, BuySell, Counterparty, IMModel,
    InitialMarginVaRModel, InitialMarginAltVaRModel, InitialMarginFactorModel,
    VariationMargin, MarktoMarket, NetSettlementPosition, units,
    'EQ' as SourceUnit
FROM tmp_union_eq_${tanggal} into EQ;

SELECT
    Snapshot_Id, tradeId, portfolioId, keyTime, keyTradeDate, keySettlementDate,
    keyMember, keyAccount, Product, KeyMarket, BuySell, Counterparty, IMModel,
    InitialMarginVaRModel, InitialMarginAltVaRModel, InitialMarginFactorModel,
    VariationMargin, MarktoMarket, NetSettlementPosition, units,
    'SBL' as SourceUnit
FROM tmp_union_sbl_${tanggal} into SBL;

SELECT
    Snapshot_Id, tradeId, portfolioId, keyTime, keyTradeDate, keySettlementDate,
    keyMember, keyAccount, Product, KeyMarket, BuySell, Counterparty, IMModel,
    InitialMarginVaRModel, InitialMarginAltVaRModel, InitialMarginFactorModel,
    VariationMargin, MarktoMarket, NetSettlementPosition, units,
    'SPAN' as SourceUnit
FROM tmp_union_span_${tanggal} into SPAN;
MERGE FROM EQ,SBL, SPAN INTO ${OUT_UNION_ALL_NAME};
"

log "STEP 17 source EQ merge : ${OUT_MERGE_UNIT1_PSE_EQ}"
log "STEP 17 source SBL merge: ${OUT_MERGE_UNIT1_SBL_RZ}"
log "STEP 17 source SPAN merge: ${OUT_MERGE_UNIT2_SPAN}"
log "STEP 17 output UNION ALL: ${OUT_UNION_ALL}"
run_paques_stage 17 "UNION ALL HASIL MERGE EQ, SBL, DAN SPAN" "$QUERY_UNION_ALL" "$OUT_UNION_ALL" 99
log "STEP 17 STATUS: SUCCESS"

# ============================================================
# FINAL OUTPUT VALIDATION - STEP 1 S.D. 17
# ============================================================

CURRENT_STAGE="FINAL OUTPUT VALIDATION - STEP 1 S.D. 17"
show_progress 99 "Validasi output Step 1-17"

[[ -s "$OUT_PSE" ]] || fail "Output STEP 2 tidak ditemukan/kosong: ${OUT_PSE}"
[[ -s "$OUT_TCS" ]] || fail "Output STEP 3 tidak ditemukan/kosong: ${OUT_TCS}"
[[ -s "$OUT_TSE_EQ" ]] || fail "Output STEP 4 tidak ditemukan/kosong: ${OUT_TSE_EQ}"
[[ -s "$OUT_TSE_SBL" ]] || fail "Output STEP 5 tidak ditemukan/kosong: ${OUT_TSE_SBL}"
[[ -s "$OUT_TSE_SPAN" ]] || fail "Output STEP 6 tidak ditemukan/kosong: ${OUT_TSE_SPAN}"
[[ -s "$OUT_PSS_SPAN" ]] || fail "Output STEP 7 tidak ditemukan/kosong: ${OUT_PSS_SPAN}"
[[ -s "$OUT_UNIT1" ]] || fail "Output Unit 1 tidak ditemukan/kosong: ${OUT_UNIT1}"
[[ -s "$OUT_STG_PORTFOLIO_EXPOSURE_EQ" ]] || fail "Output staging PortfolioSummary_Exposure_EQ tidak ditemukan/kosong: ${OUT_STG_PORTFOLIO_EXPOSURE_EQ}"
[[ -s "$OUT_MERGE_UNIT1_PSE_EQ" ]] || fail "Output merge PSE EQ dan Unit1 tidak ditemukan/kosong: ${OUT_MERGE_UNIT1_PSE_EQ}"
[[ -s "$OUT_UNIT1_SBL" ]] || fail "Output Unit 1 SBL tidak ditemukan/kosong: ${OUT_UNIT1_SBL}"
[[ -s "$OUT_STG_RZ_PORTFOLIO_EXPOSURE" ]] || fail "Output staging RZPortfolioSummary_Exposure tidak ditemukan/kosong: ${OUT_STG_RZ_PORTFOLIO_EXPOSURE}"
[[ -s "$OUT_MERGE_UNIT1_SBL_RZ" ]] || fail "Output merge Unit1 SBL dan staging tidak ditemukan/kosong: ${OUT_MERGE_UNIT1_SBL_RZ}"
[[ -s "$OUT_UNIT2" ]] || fail "Output Unit 2 tidak ditemukan/kosong: ${OUT_UNIT2}"
[[ -s "$OUT_STG_RZ_PORTFOLIO_EXPOSURE_SPAN" ]] || fail "Output Step 15 staging SPAN tidak ditemukan/kosong: ${OUT_STG_RZ_PORTFOLIO_EXPOSURE_SPAN}"
[[ -s "$OUT_MERGE_UNIT2_SPAN" ]] || fail "Output Step 16 merge SPAN dan Unit 2 tidak ditemukan/kosong: ${OUT_MERGE_UNIT2_SPAN}"
[[ -s "$OUT_UNION_ALL" ]] || fail "Output Step 17 UNION ALL tidak ditemukan/kosong: ${OUT_UNION_ALL}"

for output_file in "$OUT_PSE" "$OUT_TCS" "$OUT_TSE_EQ" "$OUT_TSE_SBL" "$OUT_TSE_SPAN" "$OUT_PSS_SPAN" "$OUT_UNIT1" "$OUT_STG_PORTFOLIO_EXPOSURE_EQ" "$OUT_MERGE_UNIT1_PSE_EQ" "$OUT_UNIT1_SBL" "$OUT_STG_RZ_PORTFOLIO_EXPOSURE" "$OUT_MERGE_UNIT1_SBL_RZ" "$OUT_UNIT2" "$OUT_STG_RZ_PORTFOLIO_EXPOSURE_SPAN" "$OUT_MERGE_UNIT2_SPAN" "$OUT_UNION_ALL"; do
    rows=$(( $(wc -l < "$output_file") - 1 ))
    log "OUTPUT: $(basename "$output_file") | path=${output_file} | data_rows=${rows} | physical_lines=$(wc -l < "$output_file") | size=$(du -h "$output_file" | awk '{print $1}')"
done
log "FINAL ROW CHECK: EQ=$(csv_data_rows "$OUT_MERGE_UNIT1_PSE_EQ") | SBL=$(csv_data_rows "$OUT_MERGE_UNIT1_SBL_RZ") | SPAN=$(csv_data_rows "$OUT_MERGE_UNIT2_SPAN") | UNION_ALL=$(csv_data_rows "$OUT_UNION_ALL")"

# Hapus seluruh output antara setelah semua step dan validasi selesai.
# File Fact_STP_Detail_Exposure (hasil Step 17) tetap dipertahankan.
log "CLEANUP: Menghapus file output antara; mempertahankan ${OUT_UNION_ALL}"
for cleanup_file in "$OUT_PSE" "$OUT_TCS" "$OUT_TSE_EQ" "$OUT_TSE_SBL" "$OUT_TSE_SPAN" "$OUT_PSS_SPAN" "$stg_portfolio_summary" "$OUT_UNIT1" "$OUT_STG_PORTFOLIO_EXPOSURE_EQ" "$OUT_MERGE_UNIT1_PSE_EQ" "$OUT_UNIT1_SBL" "$OUT_STG_RZ_PORTFOLIO_EXPOSURE" "$OUT_MERGE_UNIT1_SBL_RZ" "$OUT_UNIT2" "$OUT_STG_RZ_PORTFOLIO_EXPOSURE_SPAN" "$OUT_MERGE_UNIT2_SPAN"; do
    if [[ -e "$cleanup_file" ]]; then
        #rm -f -- "$cleanup_file"
        log "CLEANUP DELETED: $(basename "$cleanup_file")"
    fi
done
log "CLEANUP PRESERVED: $(basename "$OUT_UNION_ALL")"

ELAPSED=$(( $(date +%s) - START_TIME ))
log "============================================================"
log "STP DETAIL EXPOSURE - STEP 1 S.D. 17 COMPLETED"
print_summary "SUCCESS" "Step 1-17 selesai; Step 17 UNION ALL hasil merge EQ, SBL, dan SPAN."
show_progress 100 "Selesai sampai Step 17: UNION ALL EQ + SBL + SPAN"
printf '\n' >&3
printf '============================================================\n' >&3
printf 'STP DETAIL EXPOSURE - STEP 1 S.D. 17\n' >&3
printf 'STATUS              : SUCCESS\n' >&3
printf 'PROCESSING DATE     : %s\n' "$tanggal" >&3
printf 'SNAPSHOT ID         : %s\n' "$snapshotId" >&3
printf 'VALUE DATE          : %s\n' "$valueDate" >&3
printf 'STEP STATUS:\n' >&3
printf '  Step 1-7  : SUCCESS - Extract source data\n' >&3
printf '  Step 8    : SUCCESS - Pembentukan Unit 1\n' >&3
printf '  Step 9-10 : SUCCESS - Staging dan merge Exposure EQ\n' >&3
printf '  Step 11-13: SUCCESS - Unit 1 SBL, staging, dan merge SBL\n' >&3
printf '  Step 14-16: SUCCESS - Unit 2 SPAN, staging, dan merge SPAN\n' >&3
printf '  Step 17   : SUCCESS - UNION ALL EQ + SBL + SPAN\n' >&3
printf 'OUTPUT STEP 16 (MERGE SPAN) : %s\n' "$OUT_MERGE_UNIT2_SPAN" >&3
printf 'OUTPUT STEP 17 (UNION ALL) : %s\n' "$OUT_UNION_ALL" >&3
printf 'OUTPUT DIRECTORY       : %s\n' "$FOLDER_OUTPUT" >&3
printf 'LOG FILE                : %s\n' "$LOG_FILE" >&3
printf 'DURATION            : %s seconds (%s)\n' "$ELAPSED" "$(duration_human "$ELAPSED")" >&3
printf '============================================================\n' >&3
# FULL LOG disimpan di file log saja; tidak ditampilkan ke terminal.

exit 0


