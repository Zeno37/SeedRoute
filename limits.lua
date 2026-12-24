-- Limits of the whole-run search. After this many seconds without a route it pauses; each worker keeps its frontier.
return {seconds=300,widths={8,20,40,64},budget=3200,localBudget=14,exactBudget=6144,
    tactical=2,retries=2,horizon=3,compareEvery=4,rewind=4,shopBreadth=4,treeSize=1400}
