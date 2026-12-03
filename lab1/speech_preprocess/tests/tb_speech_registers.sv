`timescale 1ns / 1ps

module tb_speech_registers;
    reg clk = 0;
    always #10 clk = ~clk;
    reg reset_n = 0;
    reg [5:0] address = 0;
    reg bus_read = 0, bus_write = 0;
    reg [31:0] writedata = 0;
    reg [3:0] byteenable = 4'hf;
    wire waitrequest, readdatavalid, irq;
    wire [31:0] readdata;
    reg [15:0] features [0:39];

    speech_preprocess_avalon dut (
        .clk(clk), .reset_n(reset_n), .avs_address(address), .avs_read(bus_read), .avs_write(bus_write),
        .avs_writedata(writedata), .avs_byteenable(byteenable), .avs_waitrequest(waitrequest),
        .avs_readdata(readdata), .avs_readdatavalid(readdatavalid), .irq(irq)
    );

    task check;
        input condition;
        input [8*100-1:0] message;
        begin
            if (condition !== 1'b1) begin
                $display("FAIL time=%0t: %0s", $time, message);
                $stop;
            end
        end
    endtask

    task write_masked;
        input [7:0] offset;
        input [31:0] value;
        input [3:0] mask;
        integer cycles;
        begin
            @(negedge clk);
            address = offset[7:2];
            writedata = value;
            byteenable = mask;
            bus_write = 1;
            @(posedge clk);
            for (cycles = 0; waitrequest && cycles < 60; cycles = cycles + 1)
                @(posedge clk);
            check(!waitrequest, "write handshake timed out");
            @(negedge clk);
            bus_write = 0;
            byteenable = 4'hf;
        end
    endtask

    task write_reg;
        input [7:0] offset;
        input [31:0] value;
        begin
            write_masked(offset, value, 4'hf);
        end
    endtask

    task read_reg;
        input [7:0] offset;
        output [31:0] value;
        integer cycles;
        reg valid_seen;
        begin
            @(negedge clk);
            address = offset[7:2];
            bus_read = 1;
            @(posedge clk);
            for (cycles = 0; waitrequest && cycles < 60; cycles = cycles + 1)
                @(posedge clk);
            check(!waitrequest, "read handshake timed out");
            #1;
            valid_seen = readdatavalid;
            value = readdata;
            @(negedge clk);
            bus_read = 0;
            for (cycles = 0; !valid_seen && cycles < 60; cycles = cycles + 1) begin
                @(posedge clk);
                #1;
                valid_seen = readdatavalid;
                value = readdata;
            end
            check(valid_seen, "read response timed out");
        end
    endtask

    task expect_reg;
        input [7:0] offset;
        input [31:0] expected;
        reg [31:0] actual;
        begin
            read_reg(offset, actual);
            if (actual !== expected) begin
                $display("FAIL addr=%h expected=%h observed=%h time=%0t", offset, expected, actual, $time);
                $stop;
            end
        end
    endtask

    task wait_coefficient;
        input [7:0] offset;
        integer reads;
        reg [31:0] command;
        begin
            command = 0;
            for (reads = 0; !command[4] && reads < 10; reads = reads + 1)
                read_reg(offset, command);
            check(command == 32'h10, "coefficient read did not complete");
        end
    endtask

    task wait_result;
        integer cycles;
        reg [31:0] status;
        begin
            status = 0;
            for (cycles = 0; !status[8] && cycles < 20000; cycles = cycles + 1)
                read_reg(8'h08, status);
            check(status[8], "result frame timed out");
        end
    endtask

    task reset_hardware;
        begin
            @(negedge clk);
            reset_n = 0;
            repeat (4) @(negedge clk);
            reset_n = 1;
        end
    endtask

    integer index, frame;
    reg [31:0] status, expected;

    initial begin
        $readmemh("tests/default_features.mem", features);
        reset_hardware;
        expect_reg(8'h00, 32'h00010001);
        expect_reg(8'h14, 16000);
        expect_reg(8'h1c, 400);
        expect_reg(8'h20, 160);
        expect_reg(8'h24, 512);
        expect_reg(8'h28, 32'h7c29);
        write_masked(8'h28, 32'ha5, 4'b0001);
        expect_reg(8'h28, 32'h7ca5);
        write_reg(8'h28, 32'h7c29);

        write_masked(8'h94, 1, 4'b0001);
        expect_reg(8'h40, 1);
        write_reg(8'h40, 1);
        expect_reg(8'h40, 0);
        expect_reg(8'h78, 0);
        expect_reg(8'h40, 4);
        write_reg(8'h40, 4);
        expect_reg(8'h40, 0);

        write_reg(8'h4c, 17);
        write_reg(8'h50, 32'hffffc000);
        write_reg(8'h54, 5);
        expect_reg(8'h4c, 18);
        write_reg(8'h4c, 17);
        write_reg(8'h50, 0);
        write_reg(8'h54, 2);
        wait_coefficient(8'h54);
        expect_reg(8'h50, 32'hffffc000);

        write_reg(8'h64, 513);
        write_reg(8'h68, 32'h003f4000);
        write_reg(8'h6c, 5);
        expect_reg(8'h64, 0);
        write_reg(8'h64, 513);
        write_reg(8'h68, 0);
        write_reg(8'h6c, 2);
        wait_coefficient(8'h6c);
        expect_reg(8'h68, 32'h003f4000);
        write_reg(8'h68, 0);
        write_reg(8'h6c, 1);
        write_reg(8'h64, 514);
        write_reg(8'h6c, 2);
        expect_reg(8'h40, 32'h120);
        write_reg(8'h40, 32'h120);
        write_reg(8'h6c, 32'h20);
        expect_reg(8'h6c, 0);
        $display("PASS PeakRDL registers, byte enables, W1C and coefficient memories");

        write_reg(8'h04, 4);
        write_reg(8'h1c, 8);
        write_reg(8'h20, 8);
        write_reg(8'h24, 8);
        write_reg(8'h58, 32'h101);
        write_reg(8'h10, 4);
        write_reg(8'h90, 13);
        write_reg(8'h98, 13);
        write_reg(8'h9c, 16);
        write_reg(8'ha0, 2);
        for (index = 0; index < 16; index = index + 1) begin
            expected = index < 8 ? ((index == 0) ? 8 : 0) : ((index % 2) ? -8 : 8);
            write_reg(8'h94, expected);
        end
        expect_reg(8'h90, 29);
        write_reg(8'ha0, 3);
        write_reg(8'h04, 32'h79);
        repeat (200) @(negedge clk);
        check(irq, "result interrupt was not asserted");
        write_reg(8'h0c, 4);
        check(!irq, "result interrupt did not clear through W1C");
        for (frame = 0; frame < 2; frame = frame + 1) begin
            wait_result;
            expect_reg(8'h7c, 5);
            expect_reg(8'h80, frame);
            expect_reg(8'hac, 1);
            for (index = 4; index >= 0; index = index - 1) begin
                write_reg(8'h74, index);
                expect_reg(8'h78, frame == 0 ? 1 : (index == 4 ? 64 : 0));
            end
            write_reg(8'h84, 1);
        end
        expect_reg(8'h2c, 16);
        expect_reg(8'h38, 2);
        expect_reg(8'h3c, 2);
        expect_reg(8'h40, 0);
        expect_reg(8'ha4, 2);
        write_reg(8'ha4, 2);
        expect_reg(8'ha4, 0);
        $display("PASS Avalon RAM uploads, counters, two FIFO vectors and interrupts");

        reset_hardware;
        write_reg(8'h9c, 400);
        write_reg(8'ha0, 2);
        for (index = 0; index < 400; index = index + 1)
            write_reg(8'h94, ((index % 37) * 113 - 2000));
        write_reg(8'ha0, 3);
        write_reg(8'h04, 3);
        wait_result;
        expect_reg(8'h7c, 40);
        expect_reg(8'hac, 0);
        for (index = 0; index < 40; index = index + 1) begin
            write_reg(8'h74, index);
            expect_reg(8'h78, {{16{features[index][15]}}, features[index]});
        end
        write_reg(8'h84, 1);
        expect_reg(8'h7c, 0);
        expect_reg(8'h40, 0);
        $display("PASS 40 fixed-point features through the generated Avalon register map");
        $finish;
    end
endmodule
