use super::form::WEEKDAYS;
use agents::automations::Schedule;

#[derive(Clone, Copy)]
pub enum When {
    Days(&'static [u8], &'static str),
    Every(u32),
}

/// What a starter is for; the Gallery's tabs narrow to one.
#[derive(Clone, Copy, PartialEq, Debug)]
pub enum Category {
    Reviews,
    CodeHealth,
    Releases,
    Housekeeping,
}

impl Category {
    pub const ALL: [Category; 4] = [Category::Reviews, Category::CodeHealth, Category::Releases, Category::Housekeeping];

    pub fn label(self) -> &'static str {
        match self {
            Category::Reviews => "Reviews",
            Category::CodeHealth => "Code health",
            Category::Releases => "Releases",
            Category::Housekeeping => "Housekeeping",
        }
    }
}

/// A ready-made automation the Gallery offers and the editor fills in from.
pub struct Starter {
    pub icon: &'static str,
    pub category: Category,
    pub title: &'static str,
    pub blurb: &'static str,
    pub prompt: &'static str,
    pub when: When,
}

impl Starter {
    pub fn schedule(&self) -> Schedule {
        match self.when {
            When::Days(days, time) => Schedule::Days { days: days.to_vec(), time: time.into() },
            When::Every(every_min) => Schedule::Interval { every_min },
        }
    }
}

pub const STARTERS: [Starter; 8] = [
    Starter {
        icon: "eye",
        category: Category::Reviews,
        title: "PR review digest",
        blurb: "A short brief each morning on the PRs that ask for your review, and which to read first.",
        prompt: "List the open pull requests that request my review. For each, summarise the change in two lines, flag anything risky, and say which one to review first.",
        when: When::Days(&WEEKDAYS, "09:00"),
    },
    Starter {
        icon: "pull-request-draft",
        category: Category::Reviews,
        title: "Review draft PRs",
        blurb: "Reads each open draft PR and leaves review comments on anything risky.",
        prompt: "List the open draft pull requests, read each diff, and leave review comments on anything risky. Do not push commits.",
        when: When::Days(&WEEKDAYS, "10:00"),
    },
    Starter {
        icon: "shield",
        category: Category::CodeHealth,
        title: "Watch failing checks",
        blurb: "Finds the cause of each CI failure on the default branch, and fixes small flaky tests.",
        prompt: "Check the latest CI runs on the default branch. For each failure, find the cause and summarise it. Fix flaky tests only if the change is small.",
        when: When::Every(60),
    },
    Starter {
        icon: "shield-keyhole",
        category: Category::CodeHealth,
        title: "Sweep security alerts",
        blurb: "Opens a fix PR for each Dependabot alert that can be fixed safely, and lists the rest.",
        prompt: "Scan the Dependabot alerts on this repo. Open one PR per alert that can be fixed without a major version bump, and list the rest for me. Never merge a PR or dismiss an alert.",
        when: When::Days(&WEEKDAYS, "02:00"),
    },
    Starter {
        icon: "package",
        category: Category::CodeHealth,
        title: "Bump dependencies",
        blurb: "Updates dependencies within their ranges, runs the checks, and opens one PR if they pass.",
        prompt: "Update dependencies within their semver ranges, run the full check suite, and open a single PR if everything passes. If something breaks, revert and tell me which package caused it.",
        when: When::Days(&[1], "09:00"),
    },
    Starter {
        icon: "list-checks",
        category: Category::Releases,
        title: "Draft release notes",
        blurb: "Drafts the week's release notes from merged PRs, grouped into features and fixes.",
        prompt: "Collect the pull requests merged this week and draft release notes grouped into Features, Fixes and Performance. Save them as a draft; never publish.",
        when: When::Days(&[5], "16:00"),
    },
    Starter {
        icon: "settings",
        category: Category::Housekeeping,
        title: "Environment doctor",
        blurb: "Builds from a clean checkout and runs the tests, then reports what broke and why.",
        prompt: "Verify the toolchain builds from a clean checkout: install dependencies, build, run the test suite. Report what broke and why.",
        when: When::Days(&[1], "08:00"),
    },
    Starter {
        icon: "flow",
        category: Category::Housekeeping,
        title: "Repo health check",
        blurb: "Lists stale branches, unused dependencies and old TODOs, and what to clean up first.",
        prompt: "Look for stale branches, unused dependencies, and TODOs older than 90 days. Summarise what to clean up first.",
        when: When::Days(&[5], "16:00"),
    },
];

/// The starters under `category`, all of them for `None`, as indices into `STARTERS`.
pub fn in_category(category: Option<Category>) -> Vec<usize> {
    (0..STARTERS.len()).filter(|&i| category.is_none_or(|c| STARTERS[i].category == c)).collect()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn every_category_offers_a_starter_and_no_category_offers_them_all() {
        assert_eq!(in_category(None).len(), STARTERS.len());
        for c in Category::ALL {
            let shown = in_category(Some(c));
            assert!(!shown.is_empty(), "{}", c.label());
            assert!(shown.iter().all(|&i| STARTERS[i].category == c));
        }
    }
}
