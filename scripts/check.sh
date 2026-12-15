#!/bin/bash
# check.sh: quick checks for the winter theme. Run it before committing; CI runs it on every PR.
#   scripts/check.sh
# Needs only zsh and perl (both come with macOS). Takes about 10 seconds.
set -u
cd "$(dirname "$0")/.." || exit 1

ROWS=14                      # scene rows used for the render tests
WIDTHS="66 100 200"          # 66 is the narrowest width winter.zsh pins the scene at
SCENE_KEYS="sky sky2 far snow shade dark warm glow moon"

failed=0
pass() { printf '  \033[32m✓\033[0m %s\n' "$1"; }
fail() { printf '  \033[31m✗\033[0m %s\n' "$1"; [ -n "${2:-}" ] && printf '%s\n' "$2" | sed 's/^/      /'; failed=1; }
section() { printf '\n%s\n' "$1"; }

palettes=$(ls themes/ 2>/dev/null)
[ -n "$palettes" ] || { echo "No palettes found in themes/"; exit 1; }

section "Syntax"
if out=$(zsh -n winter/winter.zsh 2>&1); then pass "winter/winter.zsh"; else fail "winter/winter.zsh" "$out"; fi
if out=$(perl -c winter/lake 2>&1); then pass "winter/lake"; else fail "winter/lake" "$out"; fi

section "zsh plugin loads"
# Load it in a clean interactive zsh (no ~/.zshrc) and check the command exists.
if out=$(zsh -fic 'source winter/winter.zsh && whence -w winter _winter_precmd _winter_frame' 2>&1 </dev/null) \
   && [ "$(printf '%s\n' "$out" | grep -c ': function$')" = 3 ]; then
  pass "winter.zsh sources cleanly and defines its functions"
else
  fail "winter.zsh did not load cleanly" "$out"
fi

section "zsh plugin ignores your zsh options"
# Every function runs `emulate -L zsh`, so options like shglob or ksharrays in a .zshrc must change nothing.
for opts in "setopt shglob" "setopt ksharrays" "setopt shwordsplit"; do
  probe='_winter_colors polar-dawn; print; exec {_winter_fd}< <(printf "%s" 00000007héllo!); _winter_frame'
  want=$(zsh -fic "source winter/winter.zsh; $probe" 2>&1 </dev/null)
  got=$(zsh -fic "$opts; source winter/winter.zsh; $probe" 2>&1 </dev/null)
  if [ "$got" = "$want" ] && printf '%s' "$got" | grep -q 'héllo!'; then pass "$opts"; else fail "$opts" "$(printf '%s' "$got" | cat -v | head -3)"; fi
done

section "Bad settings fall back to the defaults"
for setting in WINTER_ROWS=abc WINTER_ROWS=-3 WINTER_COLS=-5 WINTER_COLS=1x WINTER_FPS=0.5 WINTER_FPS=abc; do
  err=$(env WINTER_THEME=themes/polar-dawn "$setting" perl -w winter/lake animate 1 2>&1 >/dev/null </dev/null)
  if [ $? = 0 ] && [ -z "$err" ]; then pass "lake with $setting"; else fail "lake with $setting" "$(printf '%s' "$err" | head -3)"; fi
done
if out=$(zsh -fic 'WINTER_ROWS=abc WINTER_SECONDS=-1 WINTER_FPS=0.5; source winter/winter.zsh; print -n "$WINTER_ROWS $WINTER_SECONDS $WINTER_FPS"' 2>&1 </dev/null) \
   && [ "${out%%$'\e7'*}" = "14 20 12" ]; then
  pass "winter.zsh with WINTER_ROWS=abc WINTER_SECONDS=-1 WINTER_FPS=0.5"
else
  fail "winter.zsh did not fall back to the defaults" "$(printf '%s' "$out" | cat -v)"
fi

section "Palette files"
for p in $palettes; do
  if out=$(perl -e '
    my ($file, @keys) = @ARGV; my (%pal, %scene, %core, @err);
    my $hex = sub { $_[0] =~ /^#[0-9a-fA-F]{6}$/ };
    open my $fh, "<", $file or die "cannot read $file\n";
    while (my $l = <$fh>) {
      chomp $l;
      if (my ($k, $v) = $l =~ /^\s*#\s*\@scene\s+(\w+)\s*=\s*(\S+)/) {
        push @err, "\@scene $k: bad color $v" unless $hex->($v); $scene{$k}++;
      } elsif ($l =~ /^\s*(#|$)/) {
        next;
      } elsif (my ($i, $c) = $l =~ /^\s*palette\s*=\s*(\d+)\s*=\s*(\S+)\s*$/) {
        push @err, "palette $i: bad color $c" unless $hex->($c);
        push @err, "palette $i: index out of range" if $i > 15;
        push @err, "palette $i: defined twice" if $pal{$i}++;
      } elsif (my ($n, $w) = $l =~ /^\s*([a-z-]+)\s*=\s*(\S+)\s*$/) {
        push @err, "$n: bad color $w" unless $hex->($w); $core{$n}++;
      } else {
        push @err, "line $.: not understood: $l";
      }
    }
    push @err, "palette $_ missing" for grep { !$pal{$_} } 0 .. 15;
    push @err, "$_ missing" for grep { !$core{$_} } qw(background foreground cursor-color);
    push @err, "\@scene $_ missing" for grep { !$scene{$_} } @keys;
    print join("\n", @err); exit(@err ? 1 : 0);
  ' "themes/$p" $SCENE_KEYS 2>&1); then pass "$p"; else fail "$p" "$out"; fi
done

section "Scene renders"
want=$((ROWS + 8))
for p in $palettes; do
  for w in $WIDTHS; do
    out=$(mktemp); err=$(mktemp)
    WINTER_THEME="themes/$p" WINTER_ROWS=$ROWS WINTER_COLS=$w perl -w winter/lake print >"$out" 2>"$err"
    status=$?
    lines=$(wc -l <"$out" | tr -d ' ')
    if [ "$status" = 0 ] && [ "$lines" = "$want" ] && [ ! -s "$err" ]; then
      pass "$p at $w columns"
    else
      fail "$p at $w columns (exit $status, $lines lines, expected $want)" "$(head -5 "$err")"
    fi
    rm -f "$out" "$err"
  done
done

section "Animation frame format"
# winter.zsh reads frames as: 8 digits (the frame size in bytes), then the frame. Check that contract.
for p in $palettes; do
  if out=$(WINTER_THEME="themes/$p" WINTER_ROWS=$ROWS WINTER_COLS=100 perl winter/lake animate 1 </dev/null | perl -e '
    binmode STDIN; local $/; my $d = <STDIN>; my ($n, $pos) = (0, 0);
    while ($pos < length $d) {
      my $head = substr($d, $pos, 8);
      die "frame $n: header is not 8 digits\n" unless $head =~ /^\d{8}$/;
      my $f = substr($d, $pos + 8, $head);
      die "frame $n: says $head bytes but only " . length($f) . " arrived\n" if length $f != $head;
      die "frame $n: does not start with a synchronized update and cursor save\n" unless $f =~ /^\e\[\?2026h\e7/;
      die "frame $n: does not end with cursor restore and end of update\n" unless $f =~ /\e8\e\[\?2026l$/;
      $pos += 8 + $head; $n++;
    }
    die "only $n frames in 1 second (expected about 12)\n" if $n < 6;
    print "$n frames\n";
  ' 2>&1); then pass "$p ($out)"; else fail "$p" "$out"; fi
done

echo
if [ "$failed" = 0 ]; then printf '\033[32mAll checks passed.\033[0m\n'; else printf '\033[31mSome checks failed.\033[0m\n'; fi
exit $failed
