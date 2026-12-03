# 09-shared-memory-consumer.R -- run by 09-shared-memory.R. ASCII only.
#
# Maps the producer's shared matrix and array, and times each read as the
# median of 7 batches of 20 calls, after one warm-up call. Every result is
# checked identical() to the same read on an ordinary copy.
obj <- Sys.getenv("SHM_OBJECT")
suppressPackageStartupMessages(library(mori))
nm <- readLines(Sys.getenv("SHM_NAMES"))
xs <- map_shared(nm[1])
as <- map_shared(nm[2])
xp <- xs[] + 0
ap <- as[] + 0
x <- if (obj == "plain") xp else xs
a <- if (obj == "plain") ap else as

tm <- function(f, reps = 20L) {
  f()
  t <- replicate(7, system.time(for (r in seq_len(reps)) f())[["elapsed"]])
  1000 * stats::median(t) / reps
}
set.seed(2)
j <- 17L
idx <- 1000001:1500000
ridx <- sample(length(xp), 500000)
rows <- sort(sample(nrow(xp), 50000))
cases <- list(
  "x[, j]  (one 4 MB column)" = function(x, a) x[, j],
  "sum(x[, j])" = function(x, a) sum(x[, j]),
  "x[1:1000, ]  (a block of rows)" = function(x, a) x[1:1000, ],
  "x[rows, j]  (50,000 sorted rows)" = function(x, a) x[rows, j],
  "a[, , k]  (one 200 x 200 slice)" = function(x, a) a[, , 50L],
  "x[idx]  (500,000 contiguous)" = function(x, a) x[idx],
  "x[ridx]  (500,000 random)" = function(x, a) x[ridx]
)
res <- NULL
for (cn in names(cases)) {
  f <- cases[[cn]]
  same <- identical(f(x, a), f(xp, ap))
  ms <- tm(function() f(x, a))
  res <- rbind(res, data.frame(case = cn, object = obj, ms = ms,
                               same = same, stringsAsFactors = FALSE))
  cat(sprintf("%-8s %-36s %8.2f ms  %s\n", obj, cn, ms,
              if (same) "" else "DIFFERENT VALUES"))
}

# edge cases, values only
chk <- function(e1, e2) if (!identical(e1, e2)) stop("values differ")
chk(x[c(NA, 3, 5), c(2, NA)], xp[c(NA, 3, 5), c(2, NA)])
chk(x[-(1:499990), -1], xp[-(1:499990), -1])
chk(x[c(TRUE, FALSE), 3, drop = FALSE], xp[c(TRUE, FALSE), 3, drop = FALSE])
chk(x[c(1, NA, 3e7, 2e7 + 1:3)], xp[c(1, NA, 3e7, 2e7 + 1:3)])
chk(a[5:1, c(NA, 2), 7:9], ap[5:1, c(NA, 2), 7:9])
chk(x[integer(0), 1:3], xp[integer(0), 1:3])
chk(x[0], xp[0])
utils::write.csv(res, Sys.getenv("SHM_OUT"), row.names = FALSE)
