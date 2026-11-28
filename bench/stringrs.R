# parvenu against stringrs (github.com/brancengregory/stringrs), which
# exports one function, string_detect(), on Rust's regex crate with rayon.
# Run after installing both. stringrs copies every string into a Rust String
# on R's thread before searching, and picks its thread count itself (rayon's
# default, all cores), so `_1` rows are parvenu's only. Given several
# patterns, string_detect() returns a tibble with a column per pattern;
# parvenu's nearest are par_detect() per pattern, and par_match_term_all()
# with `fixed = FALSE`, which returns the matching (string, pattern) pairs.
library(parvenu)
library(stringrs)
set.seed(1)
word <- function(n) {
  vapply(
    seq_len(n),
    function(i) paste(sample(letters, 8, TRUE), collapse = ""),
    ""
  )
}
vocabulary <- word(1e4)
n <- 1e6
x <- paste(
  sample(vocabulary, n, TRUE),
  sample(vocabulary, n, TRUE),
  sample(999, n, TRUE)
)
b <- function(...) {
  print(bench::mark(..., min_iterations = 3, filter_gc = FALSE)[,
    c("expression", "median")
  ])
}
cat("Threads:", parallel::detectCores(), "\n")

for (pat in c("[aeiou]{3}[0-9]", "^q.*z\\s", "abc")) {
  cat("\nDetect", pat, "in 1e6 strings\n")
  stopifnot(identical(string_detect(x, pat), par_detect(x, pat)))
  b(
    base = grepl(pat, x, perl = TRUE),
    stringrs = string_detect(x, pat),
    parvenu_1 = par_detect(x, pat, nthreads = 1),
    parvenu_all = par_detect(x, pat)
  )
}

cat("\nDetect a fixed string (stringrs calls grepl(fixed = TRUE))\n")
stopifnot(identical(
  string_detect(x, "abc", fixed = TRUE),
  par_detect(x, "abc", fixed = TRUE)
))
b(
  stringrs = string_detect(x, "abc", fixed = TRUE),
  parvenu_1 = par_detect(x, "abc", fixed = TRUE, nthreads = 1),
  parvenu_all = par_detect(x, "abc", fixed = TRUE)
)

cat("\nDetect in 1e4 strings of ~2200 bytes: the same text, longer strings\n")
xl <- unname(vapply(
  split(x, rep(1:1e4, each = 100)),
  paste,
  "",
  collapse = " "
))
pat <- "[aeiou]{4}[0-9]"
stopifnot(identical(string_detect(xl, pat), par_detect(xl, pat)))
b(
  stringrs = string_detect(xl, pat),
  parvenu_1 = par_detect(xl, pat, nthreads = 1),
  parvenu_all = par_detect(xl, pat)
)

cat("\nDetect in 1000 strings, called 1000 times\n")
xs <- x[1:1000]
b(
  stringrs = for (i in 1:1000) {
    string_detect(xs, "[aeiou]{3}[0-9]")
  },
  parvenu_1 = for (i in 1:1000) {
    par_detect(xs, "[aeiou]{3}[0-9]", nthreads = 1)
  },
  parvenu_all = for (i in 1:1000) {
    par_detect(xs, "[aeiou]{3}[0-9]")
  }
)

# stringrs keeps each compiled Regex, so its lazy DFA caches stay warm
# between iterations. parvenu clones the regex once per thread, and each
# clone warms its cache again, which dominates here: parvenu takes the same
# time on 1 thread as on 8. With a new pattern each call, stringrs took 28ms
# and parvenu 17ms. Before parvenu cloned per thread rather than per chunk,
# 4 per thread, it took 32ms here and 33ms with a new pattern each call.
cat("\nDetect an alternation of 1000 terms, 1e5 strings\n")
x5 <- x[1:1e5]
terms <- sample(vocabulary, 1000)
alternation <- paste(terms, collapse = "|")
stopifnot(identical(
  string_detect(x5, alternation),
  par_detect(x5, alternation)
))
b(
  stringrs = string_detect(x5, alternation),
  parvenu_regex = par_detect(x5, alternation),
  parvenu_terms = !is.na(par_match_term(x5, terms))
)

# Patterns as a string-by-pattern logical matrix, and as matching pairs.
by_pattern <- function(x, patterns) {
  vapply(patterns, function(p) par_detect(x, p), logical(length(x)))
}
as_pairs <- function(wide) {
  m <- unname(as.matrix(wide[-1]))
  hit <- which(t(m), arr.ind = TRUE)
  list(x = hit[, "col"], term = hit[, "row"])
}
for (k in c(10, 100)) {
  cat("\n", k, " regexes, each detected in 1e5 strings\n", sep = "")
  patterns <- paste0(sample(vocabulary, k), "|[aeiou]{3}", seq_len(k), "$")
  wide <- string_detect(x5, patterns)
  stopifnot(
    identical(unname(as.matrix(wide[-1])), unname(by_pattern(x5, patterns))),
    identical(
      as_pairs(wide),
      as.list(par_match_term_all(x5, patterns, fixed = FALSE)[c("x", "term")])
    )
  )
  b(
    stringrs = string_detect(x5, patterns),
    parvenu_wide = by_pattern(x5, patterns),
    parvenu_pairs = par_match_term_all(x5, patterns, fixed = FALSE),
    check = FALSE
  )
}
cat("\n")
print(sessionInfo())
