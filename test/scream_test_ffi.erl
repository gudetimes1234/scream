-module(scream_test_ffi).

-export([min_heap_size/0, time_samples/2, time_prepared/3, term_words/1]).

min_heap_size() ->
    {min_heap_size, Words} = erlang:process_info(self(), min_heap_size),
    Words.

%% A term's size in words: as it sits in this process, with shared subterms
%% counted once, and flat, as it would be after being copied to another
%% process (a message or a spawn's closure), which does not keep sharing.
term_words(Term) ->
    {erts_debug:size(Term), erts_debug:flat_size(Term)}.

%% Run Fun (zero arguments) Count times, each in a freshly spawned process so
%% heap and GC state cannot leak between samples. Anything Fun closes over is
%% copied into the new process before the clock starts. Returns the elapsed
%% microseconds of each call.
time_samples(Fun, Count) ->
    time_prepared(fun() -> ok end, fun(_) -> Fun() end, Count).

%% Like time_samples, but each fresh process first runs Prepare() (untimed)
%% and then times Run(Prepared). Use it when the input holds many references
%% to one big term (a list of elements that each point at the same document):
%% copying into a process does not preserve sharing, so such a list is
%% rebuilt inside the process instead of being copied.
time_prepared(Prepare, Run, Count) ->
    [sample(Prepare, Run) || _ <- lists:seq(1, Count)].

sample(Prepare, Run) ->
    Parent = self(),
    {Pid, Ref} =
        spawn_monitor(fun() ->
            Prepared = Prepare(),
            %% Settle the heap so the first collection that moves the copied
            %% document does not land inside the timed part.
            erlang:garbage_collect(),
            Start = erlang:monotonic_time(microsecond),
            _ = Run(Prepared),
            Elapsed = erlang:monotonic_time(microsecond) - Start,
            Parent ! {sample, self(), Elapsed}
        end),
    receive
        {sample, Pid, Elapsed} ->
            erlang:demonitor(Ref, [flush]),
            Elapsed;
        {'DOWN', Ref, process, Pid, Reason} ->
            erlang:error({sample_failed, Reason})
    end.
