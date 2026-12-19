# Sum the integers from 1 through 10.
# The final accumulator value (55) is stored at data memory address 0.

        addiu $t0, $zero, 10      # counter = 10
        addiu $t1, $zero, 0       # sum = 0

loop:
        addu  $t1, $t1, $t0       # sum += counter
        addiu $t0, $t0, -1        # counter--
        bne   $t0, $zero, loop

        sw    $t1, 0($zero)       # save sum for observation
        lw    $t2, 0($zero)       # read back the result (55)
done:
        j     done                # stop in a self-loop
